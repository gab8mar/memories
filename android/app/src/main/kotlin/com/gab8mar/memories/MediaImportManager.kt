package com.gab8mar.memories

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Intent
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.ext.SdkExtensions
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import androidx.exifinterface.media.ExifInterface
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.zip.ZipInputStream

class MediaImportManager(private val activity: Activity) {
    companion object {
        private const val METHOD_CHANNEL = "com.gab8mar.memories/importer"
        private const val EVENT_CHANNEL = "com.gab8mar.memories/importer_events"
        private const val REQ_PICK_CLOUD_MEDIA = 4101
        private const val REQ_PICK_TAKEOUT_ZIPS = 4102
        private const val MAX_JSON_BYTES = 256 * 1024
        private const val MIN_VALID_TIMESTAMP_MS = 946_684_800_000L // 2000-01-01T00:00:00Z
        private const val BASE_FOLDER = "Google Fotos"
        private const val BUFFER_SIZE = 64 * 1024

        private val IMAGE_EXTENSIONS = setOf(
            "jpg", "jpeg", "png", "webp", "heic", "heif", "gif", "bmp",
        )
        private val VIDEO_EXTENSIONS = setOf(
            "mp4", "mov", "mkv", "webm", "3gp", "m4v",
        )
        private val JPEG_EXTENSIONS = setOf("jpg", "jpeg")

        private val IGNORED_TAKEOUT_FOLDERS = setOf(
            "takeout",
            "google photos",
            "google fotos",
            "untitled",
            "sin título",
            "sin titulo",
        )
        private val YEAR_FOLDER_REGEX = Regex(
            "^(photos from|fotos de|fotos del)\\s+\\d{4}$",
            RegexOption.IGNORE_CASE,
        )
        private val SUPPLEMENTAL_JSON_REGEX = Regex(
            "\\.supplemental-metadata(\\(\\d+\\))?\\.json$|\\.suppl(\\.meta)?(\\(\\d+\\))?\\.json$|\\.json$",
            RegexOption.IGNORE_CASE,
        )
        private val EDITED_SUFFIX_REGEX = Regex(
            "-(edited|editado)(\\(\\d+\\))?$",
            RegexOption.IGNORE_CASE,
        )
        private val EXIF_DATE_FORMATS = listOf(
            "yyyy:MM:dd HH:mm:ss",
            "yyyy:MM:dd HH:mm:ssXXX",
            "yyyy-MM-dd HH:mm:ss",
        )
    }

    private val executor = Executors.newSingleThreadExecutor()
    private val cancelFlag = AtomicBoolean(false)
    private val isImporting = AtomicBoolean(false)
    private val pendingSharedLock = Any()
    private val pendingSharedUris = LinkedHashSet<Uri>()

    @Volatile
    private var eventSink: EventChannel.EventSink? = null
    private var pendingMethodResult: MethodChannel.Result? = null
    private var pendingSource: String? = null

    fun attach(messenger: BinaryMessenger) {
        MethodChannel(messenger, METHOD_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "pickCloudMedia" -> launchCloudMediaPicker(result)
                "pickTakeoutZips" -> launchTakeoutZipPicker(result)
                "hasPendingSharedImport" -> {
                    val hasPending = synchronized(pendingSharedLock) {
                        pendingSharedUris.isNotEmpty()
                    }
                    result.success(hasPending)
                }

                "consumePendingSharedImport" -> consumePendingSharedImport(result)
                "cancelImport" -> {
                    cancelFlag.set(true)
                    result.success(true)
                }

                else -> result.notImplemented()
            }
        }

        EventChannel(messenger, EVENT_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    val count = synchronized(pendingSharedLock) { pendingSharedUris.size }
                    if (count > 0) {
                        emitEvent(mapOf("type" to "shared_received", "count" to count))
                    }
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            },
        )
    }

    fun dispose() {
        eventSink = null
        cancelFlag.set(true)
        pendingMethodResult = null
        executor.shutdownNow()
    }

    fun handleIntent(intent: Intent?) {
        if (intent == null) return
        val action = intent.action ?: return
        if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) return

        val incomingType = intent.type?.lowercase(Locale.ROOT)
        if (incomingType != null &&
            !incomingType.startsWith("image/") &&
            !incomingType.startsWith("video/") &&
            incomingType != "*/*"
        ) {
            return
        }

        val extracted = LinkedHashSet<Uri>()
        when (action) {
            Intent.ACTION_SEND -> {
                val streamUri = getParcelableExtraCompat<Uri>(intent, Intent.EXTRA_STREAM)
                if (streamUri != null) {
                    extracted.add(streamUri)
                }
            }

            Intent.ACTION_SEND_MULTIPLE -> {
                val list = getParcelableArrayListExtraCompat<Uri>(intent, Intent.EXTRA_STREAM)
                if (list != null) {
                    extracted.addAll(list)
                }
            }
        }

        if (extracted.isEmpty()) {
            val clipData = intent.clipData
            if (clipData != null) {
                for (i in 0 until clipData.itemCount) {
                    clipData.getItemAt(i).uri?.let { extracted.add(it) }
                }
            }
        }

        if (extracted.isEmpty()) return

        val totalPending = synchronized(pendingSharedLock) {
            pendingSharedUris.addAll(extracted)
            pendingSharedUris.size
        }
        emitEvent(mapOf("type" to "shared_received", "count" to totalPending))
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQ_PICK_CLOUD_MEDIA && requestCode != REQ_PICK_TAKEOUT_ZIPS) {
            return false
        }

        val result = pendingMethodResult
        val source = pendingSource ?: if (requestCode == REQ_PICK_CLOUD_MEDIA) "picker" else "takeout"
        pendingMethodResult = null
        pendingSource = null

        if (result == null) return true

        val uris = extractResultUris(data)
        if (resultCode != Activity.RESULT_OK || uris.isEmpty()) {
            result.success(
                summaryMap(
                    imported = 0,
                    skipped = 0,
                    failed = 0,
                    total = 0,
                    cancelled = true,
                    empty = false,
                ),
            )
            return true
        }

        if (requestCode == REQ_PICK_TAKEOUT_ZIPS) {
            startTakeoutImport(uris, result)
        } else {
            startUriListImport(uris, source, result)
        }
        return true
    }

    private fun launchCloudMediaPicker(result: MethodChannel.Result) {
        if (isBusy(result)) return
        pendingMethodResult = result
        pendingSource = "picker"

        val supportsPhotoPicker = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU ||
            (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
                SdkExtensions.getExtensionVersion(Build.VERSION_CODES.R) >= 2)

        if (supportsPhotoPicker) {
            try {
                val intent = Intent(MediaStore.ACTION_PICK_IMAGES).apply {
                    putExtra(
                        MediaStore.EXTRA_PICK_IMAGES_MAX,
                        MediaStore.getPickImagesMaxLimit(),
                    )
                }
                @Suppress("DEPRECATION")
                activity.startActivityForResult(intent, REQ_PICK_CLOUD_MEDIA)
                return
            } catch (_: ActivityNotFoundException) {
                // Fall back to SAF document picker below.
            } catch (_: Exception) {
                // Fall back to SAF document picker below.
            }
        }

        try {
            val fallbackIntent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
                putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("image/*", "video/*"))
                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            @Suppress("DEPRECATION")
            activity.startActivityForResult(fallbackIntent, REQ_PICK_CLOUD_MEDIA)
        } catch (e: Exception) {
            pendingMethodResult = null
            pendingSource = null
            result.error("PICKER_ERROR", e.message ?: "No se pudo abrir el selector.", null)
        }
    }

    private fun launchTakeoutZipPicker(result: MethodChannel.Result) {
        if (isBusy(result)) return
        pendingMethodResult = result
        pendingSource = "takeout"

        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "application/zip"
                putExtra(
                    Intent.EXTRA_MIME_TYPES,
                    arrayOf(
                        "application/zip",
                        "application/x-zip-compressed",
                        "application/octet-stream",
                    ),
                )
                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, REQ_PICK_TAKEOUT_ZIPS)
        } catch (e: Exception) {
            pendingMethodResult = null
            pendingSource = null
            result.error("PICKER_ERROR", e.message ?: "No se pudo abrir el selector de archivos.", null)
        }
    }

    private fun consumePendingSharedImport(result: MethodChannel.Result) {
        val uris = synchronized(pendingSharedLock) {
            if (pendingSharedUris.isEmpty()) {
                emptyList()
            } else {
                val copy = pendingSharedUris.toList()
                pendingSharedUris.clear()
                copy
            }
        }
        if (uris.isEmpty()) {
            result.success(
                summaryMap(
                    imported = 0,
                    skipped = 0,
                    failed = 0,
                    total = 0,
                    cancelled = false,
                    empty = true,
                ),
            )
            return
        }
        if (pendingMethodResult != null || isImporting.get()) {
            synchronized(pendingSharedLock) {
                pendingSharedUris.addAll(uris)
            }
            result.error("BUSY", "Ya hay una importación en curso.", null)
            return
        }
        startUriListImport(uris, "share", result)
    }

    private fun isBusy(result: MethodChannel.Result): Boolean {
        if (pendingMethodResult != null || isImporting.get()) {
            result.error("BUSY", "Ya hay una importación en curso.", null)
            return true
        }
        return false
    }

    private fun startUriListImport(
        uris: List<Uri>,
        source: String,
        result: MethodChannel.Result,
    ) {
        cancelFlag.set(false)
        isImporting.set(true)
        emitProgress(
            source = source,
            processed = 0,
            total = uris.size,
            imported = 0,
            skipped = 0,
            failed = 0,
            currentName = "",
        )

        executor.execute {
            var imported = 0
            var skipped = 0
            var failed = 0
            var processed = 0
            val tmpDir = prepareTempDir()

            try {
                for (uri in uris) {
                    if (cancelFlag.get()) break

                    val meta = queryUriMetadata(uri)
                    val initialName = meta.displayName ?: fallbackNameForUri(uri, meta.mimeType, processed)
                    val resolvedMime = resolveMimeType(initialName, meta.mimeType)
                    val isVideo = resolvedMime.startsWith("video/")
                    val isImage = resolvedMime.startsWith("image/")

                    emitProgress(
                        source = source,
                        processed = processed,
                        total = uris.size,
                        imported = imported,
                        skipped = skipped,
                        failed = failed,
                        currentName = initialName,
                    )

                    if (!isImage && !isVideo) {
                        failed++
                        processed++
                        continue
                    }

                    val ext = extensionForNameOrMime(initialName, resolvedMime, isVideo)
                    val safeName = ensureExtension(sanitizeFileName(initialName), ext)
                    val tmpFile = File(tmpDir, "item_${System.nanoTime()}.$ext")
                    try {
                        val copied = copyUriToFile(uri, tmpFile)
                        if (!copied || !tmpFile.exists() || tmpFile.length() == 0L) {
                            if (cancelFlag.get()) break
                            failed++
                        } else {
                            val dateTakenMs = resolveDateTakenForUri(
                                tmpFile = tmpFile,
                                isImage = isImage,
                                fallbackDateMs = meta.dateTakenMs,
                            )
                            val relativeSubfolder = BASE_FOLDER
                            when (
                                saveTempFileToMediaStore(
                                    tmpFile = tmpFile,
                                    displayName = safeName,
                                    mimeType = resolvedMime,
                                    isVideo = isVideo,
                                    dateTakenMs = dateTakenMs,
                                    subfolder = relativeSubfolder,
                                )
                            ) {
                                SaveOutcome.IMPORTED -> imported++
                                SaveOutcome.SKIPPED -> skipped++
                                SaveOutcome.FAILED -> failed++
                            }
                        }
                    } catch (_: Exception) {
                        failed++
                    } finally {
                        tmpFile.delete()
                    }
                    processed++
                    emitProgress(
                        source = source,
                        processed = processed,
                        total = uris.size,
                        imported = imported,
                        skipped = skipped,
                        failed = failed,
                        currentName = safeName,
                    )
                }

                val summary = summaryMap(
                    imported = imported,
                    skipped = skipped,
                    failed = failed,
                    total = uris.size,
                    cancelled = cancelFlag.get(),
                    empty = false,
                )
                activity.runOnUiThread { result.success(summary) }
            } catch (e: Exception) {
                activity.runOnUiThread {
                    result.error("IMPORT_ERROR", e.message ?: "Error al importar archivos.", null)
                }
            } finally {
                isImporting.set(false)
                cleanupTempDir(tmpDir)
            }
        }
    }

    private fun startTakeoutImport(
        zipUris: List<Uri>,
        result: MethodChannel.Result,
    ) {
        cancelFlag.set(false)
        isImporting.set(true)
        emitProgress(
            source = "takeout",
            processed = 0,
            total = 0,
            imported = 0,
            skipped = 0,
            failed = 0,
            currentName = "Analizando archivo...",
        )

        executor.execute {
            var imported = 0
            var skipped = 0
            var failed = 0
            var processed = 0
            var grandTotal = 0
            val tmpDir = prepareTempDir()

            try {
                // Pass 1: collect sidecar JSON timestamps and total media count across ZIPs.
                val sidecarMaps = ArrayList<TakeoutSidecarIndex>()
                for (zipUri in zipUris) {
                    if (cancelFlag.get()) break
                    val index = scanTakeoutZip(zipUri)
                    sidecarMaps.add(index)
                    grandTotal += index.mediaCount
                }

                emitProgress(
                    source = "takeout",
                    processed = 0,
                    total = grandTotal,
                    imported = 0,
                    skipped = 0,
                    failed = 0,
                    currentName = if (grandTotal == 0) "" else "Iniciando restauración...",
                )

                // Pass 2: stream media entries directly to temp file and insert into MediaStore.
                val buffer = ByteArray(BUFFER_SIZE)
                for (i in zipUris.indices) {
                    if (cancelFlag.get()) break
                    val zipUri = zipUris[i]
                    val index = sidecarMaps[i]
                    val input = activity.contentResolver.openInputStream(zipUri) ?: continue
                    ZipInputStream(BufferedInputStream(input, BUFFER_SIZE)).use { zis ->
                        while (!cancelFlag.get()) {
                            val entry = zis.nextEntry ?: break
                            try {
                                if (entry.isDirectory) continue
                                val entryName = entry.name.replace('\\', '/')
                                if (!isSupportedTakeoutMedia(entryName)) continue

                                val fileName = entryName.substringAfterLast('/')
                                val safeName = sanitizeFileName(fileName)
                                val ext = safeName.substringAfterLast('.', "").lowercase(Locale.ROOT)
                                val isVideo = ext in VIDEO_EXTENSIONS
                                val mimeType = resolveMimeType(safeName, null)

                                emitProgress(
                                    source = "takeout",
                                    processed = processed,
                                    total = grandTotal,
                                    imported = imported,
                                    skipped = skipped,
                                    failed = failed,
                                    currentName = safeName,
                                )

                                val tmpFile = File(tmpDir, "tk_${System.nanoTime()}.$ext")
                                try {
                                    var bytesWritten = 0L
                                    FileOutputStream(tmpFile).use { fos ->
                                        while (!cancelFlag.get()) {
                                            val read = zis.read(buffer)
                                            if (read <= 0) break
                                            fos.write(buffer, 0, read)
                                            bytesWritten += read
                                        }
                                    }

                                    if (cancelFlag.get()) break

                                    if (bytesWritten == 0L) {
                                        failed++
                                    } else {
                                        val jsonTimestampMs = index.findTimestampMs(entryName)
                                        val exifTimestampMs = if (!isVideo) readExifTimestampMs(tmpFile) else null
                                        val entryTimeMs = entry.time.takeIf { it >= MIN_VALID_TIMESTAMP_MS }
                                        val finalDateMs = jsonTimestampMs
                                            ?: exifTimestampMs
                                            ?: entryTimeMs
                                            ?: System.currentTimeMillis()

                                        if (!isVideo && ext in JPEG_EXTENSIONS && exifTimestampMs == null && jsonTimestampMs != null) {
                                            writeExifDateIfMissing(tmpFile, jsonTimestampMs)
                                        }

                                        val albumSub = resolveTakeoutAlbumSubfolder(entryName)
                                        val subfolder = if (albumSub != null) {
                                            "$BASE_FOLDER/$albumSub"
                                        } else {
                                            BASE_FOLDER
                                        }

                                        when (
                                            saveTempFileToMediaStore(
                                                tmpFile = tmpFile,
                                                displayName = safeName,
                                                mimeType = mimeType,
                                                isVideo = isVideo,
                                                dateTakenMs = finalDateMs,
                                                subfolder = subfolder,
                                            )
                                        ) {
                                            SaveOutcome.IMPORTED -> imported++
                                            SaveOutcome.SKIPPED -> skipped++
                                            SaveOutcome.FAILED -> failed++
                                        }
                                    }
                                } catch (_: Exception) {
                                    failed++
                                } finally {
                                    tmpFile.delete()
                                }

                                processed++
                                emitProgress(
                                    source = "takeout",
                                    processed = processed,
                                    total = grandTotal,
                                    imported = imported,
                                    skipped = skipped,
                                    failed = failed,
                                    currentName = safeName,
                                )
                            } finally {
                                zis.closeEntry()
                            }
                        }
                    }
                }

                val summary = summaryMap(
                    imported = imported,
                    skipped = skipped,
                    failed = failed,
                    total = grandTotal,
                    cancelled = cancelFlag.get(),
                    empty = grandTotal == 0 && !cancelFlag.get(),
                )
                activity.runOnUiThread { result.success(summary) }
            } catch (e: Exception) {
                activity.runOnUiThread {
                    result.error("TAKEOUT_ERROR", e.message ?: "No se pudo leer el archivo ZIP.", null)
                }
            } finally {
                isImporting.set(false)
                cleanupTempDir(tmpDir)
            }
        }
    }

    private fun scanTakeoutZip(zipUri: Uri): TakeoutSidecarIndex {
        val exactTimestamps = HashMap<String, Long>()
        val dirEntries = HashMap<String, MutableList<Pair<String, Long>>>()
        var mediaCount = 0

        val input = activity.contentResolver.openInputStream(zipUri)
            ?: return TakeoutSidecarIndex(exactTimestamps, dirEntries, 0)

        val buffer = ByteArray(8192)
        ZipInputStream(BufferedInputStream(input, BUFFER_SIZE)).use { zis ->
            while (!cancelFlag.get()) {
                val entry = zis.nextEntry ?: break
                try {
                    if (entry.isDirectory) continue
                    val entryName = entry.name.replace('\\', '/')
                    if (shouldIgnoreTakeoutEntry(entryName)) continue

                    if (entryName.lowercase(Locale.ROOT).endsWith(".json")) {
                        val knownSize = entry.size
                        if (knownSize > MAX_JSON_BYTES) continue
                        val baos = ByteArrayOutputStream()
                        var totalRead = 0
                        var exceeded = false
                        while (!cancelFlag.get()) {
                            val read = zis.read(buffer)
                            if (read <= 0) break
                            totalRead += read
                            if (totalRead > MAX_JSON_BYTES) {
                                exceeded = true
                                break
                            }
                            baos.write(buffer, 0, read)
                        }
                        if (exceeded || totalRead == 0) continue

                        val tsMs = parseTakeoutJsonTimestampMs(baos.toString("UTF-8")) ?: continue
                        val dirLower = entryName.substringBeforeLast('/', "").lowercase(Locale.ROOT)
                        val fileLower = entryName.substringAfterLast('/').lowercase(Locale.ROOT)
                        val cleaned = fileLower.replace(SUPPLEMENTAL_JSON_REGEX, "")
                        if (cleaned.isNotEmpty()) {
                            exactTimestamps["$dirLower/$cleaned"] = tsMs
                            val list = dirEntries.getOrPut(dirLower) { ArrayList() }
                            list.add(cleaned to tsMs)
                        }
                    } else if (isSupportedTakeoutMedia(entryName)) {
                        mediaCount++
                    }
                } catch (_: Exception) {
                    // Ignore malformed sidecar entries and continue scanning.
                } finally {
                    zis.closeEntry()
                }
            }
        }
        return TakeoutSidecarIndex(exactTimestamps, dirEntries, mediaCount)
    }

    private fun parseTakeoutJsonTimestampMs(jsonText: String): Long? {
        return try {
            val root = JSONObject(jsonText)
            val taken = root.optJSONObject("photoTakenTime")
                ?: root.optJSONObject("creationTime")
                ?: return null
            val rawStr = taken.optString("timestamp", "")
            val rawLong = rawStr.toLongOrNull() ?: taken.optLong("timestamp", -1L)
            if (rawLong <= 0L) return null
            val ms = if (rawLong < 100_000_000_000L) rawLong * 1000L else rawLong
            ms.takeIf { it >= MIN_VALID_TIMESTAMP_MS }
        } catch (_: Exception) {
            null
        }
    }

    private fun shouldIgnoreTakeoutEntry(entryName: String): Boolean {
        val lower = entryName.lowercase(Locale.ROOT)
        if (lower.startsWith("__macosx/") || lower.contains("/__macosx/")) return true
        val fileName = entryName.substringAfterLast('/')
        if (fileName.isEmpty() || fileName.startsWith("._")) return true
        return false
    }

    private fun isSupportedTakeoutMedia(entryName: String): Boolean {
        if (shouldIgnoreTakeoutEntry(entryName)) return false
        val fileName = entryName.substringAfterLast('/')
        val ext = fileName.substringAfterLast('.', "").lowercase(Locale.ROOT)
        return ext in IMAGE_EXTENSIONS || ext in VIDEO_EXTENSIONS
    }

    private fun resolveTakeoutAlbumSubfolder(entryName: String): String? {
        val parent = entryName.substringBeforeLast('/', "")
        if (parent.isEmpty()) return null
        val folder = parent.substringAfterLast('/').trim()
        if (folder.isEmpty()) return null
        val lower = folder.lowercase(Locale.ROOT)
        if (lower in IGNORED_TAKEOUT_FOLDERS) return null
        if (YEAR_FOLDER_REGEX.matches(lower)) return null
        return sanitizeFolderName(folder).takeIf { it.isNotEmpty() }
    }

    private fun saveTempFileToMediaStore(
        tmpFile: File,
        displayName: String,
        mimeType: String,
        isVideo: Boolean,
        dateTakenMs: Long,
        subfolder: String,
    ): SaveOutcome {
        val fileSize = tmpFile.length()
        if (fileSize <= 0L) return SaveOutcome.FAILED

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val baseDir = if (isVideo) Environment.DIRECTORY_MOVIES else Environment.DIRECTORY_PICTURES
            val relativePath = "$baseDir/$subfolder/"
            val collection = if (isVideo) {
                MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            } else {
                MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            }

            if (existsInMediaStore(collection, displayName, fileSize, relativePath)) {
                return SaveOutcome.SKIPPED
            }

            val dateSec = dateTakenMs / 1000L
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, displayName)
                put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
                put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
                put(MediaStore.MediaColumns.DATE_TAKEN, dateTakenMs)
                put(MediaStore.MediaColumns.DATE_MODIFIED, dateSec)
                put(MediaStore.MediaColumns.DATE_ADDED, dateSec)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }

            val targetUri = activity.contentResolver.insert(collection, values) ?: return SaveOutcome.FAILED
            return try {
                val out = activity.contentResolver.openOutputStream(targetUri)
                    ?: throw IllegalStateException("Cannot open output stream")
                out.use { outputStream ->
                    FileInputStream(tmpFile).use { inputStream ->
                        inputStream.copyTo(outputStream, BUFFER_SIZE)
                    }
                }
                val doneValues = ContentValues().apply {
                    put(MediaStore.MediaColumns.IS_PENDING, 0)
                    put(MediaStore.MediaColumns.DATE_MODIFIED, dateSec)
                }
                activity.contentResolver.update(targetUri, doneValues, null, null)
                SaveOutcome.IMPORTED
            } catch (_: Exception) {
                try {
                    activity.contentResolver.delete(targetUri, null, null)
                } catch (_: Exception) {
                }
                SaveOutcome.FAILED
            }
        } else {
            val publicDirType = if (isVideo) Environment.DIRECTORY_MOVIES else Environment.DIRECTORY_PICTURES
            @Suppress("DEPRECATION")
            val rootDir = Environment.getExternalStoragePublicDirectory(publicDirType)
            val targetDir = File(rootDir, subfolder)
            if (!targetDir.exists()) {
                targetDir.mkdirs()
            }
            val candidate = File(targetDir, displayName)
            if (candidate.exists() && candidate.length() == fileSize) {
                return SaveOutcome.SKIPPED
            }
            val targetFile = if (candidate.exists()) uniqueFileInDir(targetDir, displayName) else candidate
            return try {
                tmpFile.copyTo(targetFile, overwrite = false)
                targetFile.setLastModified(dateTakenMs)
                MediaScannerConnection.scanFile(
                    activity,
                    arrayOf(targetFile.absolutePath),
                    arrayOf(mimeType),
                    null,
                )
                SaveOutcome.IMPORTED
            } catch (_: Exception) {
                SaveOutcome.FAILED
            }
        }
    }

    private fun existsInMediaStore(
        collection: Uri,
        displayName: String,
        fileSize: Long,
        relativePath: String,
    ): Boolean {
        return try {
            val projection = arrayOf(MediaStore.MediaColumns._ID)
            val selection = "${MediaStore.MediaColumns.DISPLAY_NAME} = ? AND " +
                "${MediaStore.MediaColumns.SIZE} = ? AND " +
                "${MediaStore.MediaColumns.RELATIVE_PATH} = ?"
            val args = arrayOf(displayName, fileSize.toString(), relativePath)
            activity.contentResolver.query(collection, projection, selection, args, null)?.use { cursor ->
                cursor.moveToFirst()
            } ?: false
        } catch (_: Exception) {
            false
        }
    }

    private fun queryUriMetadata(uri: Uri): UriMetadata {
        var displayName: String? = null
        var dateTakenMs: Long? = null
        var mimeType: String? = try {
            activity.contentResolver.getType(uri)
        } catch (_: Exception) {
            null
        }

        val projection = arrayOf(
            OpenableColumns.DISPLAY_NAME,
            MediaStore.MediaColumns.DATE_TAKEN,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
        )
        try {
            activity.contentResolver.query(uri, projection, null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val nameIdx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (nameIdx >= 0 && !cursor.isNull(nameIdx)) {
                        displayName = cursor.getString(nameIdx)
                    }
                    val dateIdx = cursor.getColumnIndex(MediaStore.MediaColumns.DATE_TAKEN)
                    if (dateIdx >= 0 && !cursor.isNull(dateIdx)) {
                        val v = cursor.getLong(dateIdx)
                        if (v >= MIN_VALID_TIMESTAMP_MS) dateTakenMs = v
                    }
                    if (dateTakenMs == null) {
                        val modIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_LAST_MODIFIED)
                        if (modIdx >= 0 && !cursor.isNull(modIdx)) {
                            val v = cursor.getLong(modIdx)
                            if (v >= MIN_VALID_TIMESTAMP_MS) dateTakenMs = v
                        }
                    }
                    if (mimeType.isNullOrBlank()) {
                        val mimeIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_MIME_TYPE)
                        if (mimeIdx >= 0 && !cursor.isNull(mimeIdx)) {
                            mimeType = cursor.getString(mimeIdx)
                        }
                    }
                }
            }
        } catch (_: Exception) {
            // Some providers don't support all projection columns; retry with DISPLAY_NAME only.
            try {
                activity.contentResolver.query(
                    uri,
                    arrayOf(OpenableColumns.DISPLAY_NAME),
                    null,
                    null,
                    null,
                )?.use { cursor ->
                    if (cursor.moveToFirst() && !cursor.isNull(0)) {
                        displayName = cursor.getString(0)
                    }
                }
            } catch (_: Exception) {
            }
        }

        return UriMetadata(displayName, mimeType, dateTakenMs)
    }

    private fun copyUriToFile(uri: Uri, target: File): Boolean {
        val input = activity.contentResolver.openInputStream(uri) ?: return false
        val buffer = ByteArray(BUFFER_SIZE)
        input.use { ins ->
            FileOutputStream(target).use { outs ->
                while (!cancelFlag.get()) {
                    val read = ins.read(buffer)
                    if (read <= 0) break
                    outs.write(buffer, 0, read)
                }
            }
        }
        return !cancelFlag.get()
    }

    private fun resolveDateTakenForUri(
        tmpFile: File,
        isImage: Boolean,
        fallbackDateMs: Long?,
    ): Long {
        if (isImage) {
            val exifMs = readExifTimestampMs(tmpFile)
            if (exifMs != null) return exifMs
        }
        return fallbackDateMs ?: System.currentTimeMillis()
    }

    private fun readExifTimestampMs(file: File): Long? {
        return try {
            val exif = ExifInterface(file.absolutePath)
            val raw = exif.getAttribute(ExifInterface.TAG_DATETIME_ORIGINAL)
                ?: exif.getAttribute(ExifInterface.TAG_DATETIME_DIGITIZED)
                ?: exif.getAttribute(ExifInterface.TAG_DATETIME)
                ?: return null
            val trimmed = raw.trim()
            for (pattern in EXIF_DATE_FORMATS) {
                try {
                    val fmt = SimpleDateFormat(pattern, Locale.US)
                    val parsed = fmt.parse(trimmed)
                    if (parsed != null && parsed.time >= MIN_VALID_TIMESTAMP_MS) {
                        return parsed.time
                    }
                } catch (_: Exception) {
                }
            }
            null
        } catch (_: Exception) {
            null
        }
    }

    private fun writeExifDateIfMissing(file: File, timestampMs: Long) {
        try {
            val exif = ExifInterface(file.absolutePath)
            if (exif.getAttribute(ExifInterface.TAG_DATETIME_ORIGINAL) != null) return
            val fmt = SimpleDateFormat("yyyy:MM:dd HH:mm:ss", Locale.US).apply {
                timeZone = TimeZone.getDefault()
            }
            val value = fmt.format(Date(timestampMs))
            exif.setAttribute(ExifInterface.TAG_DATETIME_ORIGINAL, value)
            exif.setAttribute(ExifInterface.TAG_DATETIME_DIGITIZED, value)
            exif.setAttribute(ExifInterface.TAG_DATETIME, value)
            exif.saveAttributes()
        } catch (_: Exception) {
            // Non-fatal: MediaStore DATE_TAKEN still preserves the timestamp.
        }
    }

    private fun resolveMimeType(fileName: String, declaredMime: String?): String {
        val cleaned = declaredMime?.trim()?.lowercase(Locale.ROOT)
        if (!cleaned.isNullOrEmpty() && cleaned != "*/*" && cleaned != "application/octet-stream") {
            if (cleaned.startsWith("image/") || cleaned.startsWith("video/")) {
                return cleaned
            }
        }
        val ext = fileName.substringAfterLast('.', "").lowercase(Locale.ROOT)
        val fromMap = if (ext.isNotEmpty()) {
            MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
        } else {
            null
        }
        if (!fromMap.isNullOrBlank()) return fromMap.lowercase(Locale.ROOT)
        return when (ext) {
            in VIDEO_EXTENSIONS -> "video/$ext"
            "jpg", "jpeg" -> "image/jpeg"
            "heic" -> "image/heic"
            "heif" -> "image/heif"
            in IMAGE_EXTENSIONS -> "image/$ext"
            else -> cleaned ?: "application/octet-stream"
        }
    }

    private fun extensionForNameOrMime(fileName: String, mimeType: String, isVideo: Boolean): String {
        val fromName = fileName.substringAfterLast('.', "").lowercase(Locale.ROOT)
        if (fromName in IMAGE_EXTENSIONS || fromName in VIDEO_EXTENSIONS) return fromName
        val fromMime = MimeTypeMap.getSingleton().getExtensionFromMimeType(mimeType)?.lowercase(Locale.ROOT)
        if (!fromMime.isNullOrBlank()) return fromMime
        return if (isVideo) "mp4" else "jpg"
    }

    private fun fallbackNameForUri(uri: Uri, mimeType: String?, index: Int): String {
        val isVideo = mimeType?.startsWith("video/") == true
        val ext = if (mimeType != null) {
            MimeTypeMap.getSingleton().getExtensionFromMimeType(mimeType)?.lowercase(Locale.ROOT)
        } else {
            null
        } ?: if (isVideo) "mp4" else "jpg"
        val seg = uri.lastPathSegment?.substringAfterLast('/')?.takeIf { it.isNotBlank() }
        return seg ?: "memoria_${System.currentTimeMillis()}_$index.$ext"
    }

    private fun ensureExtension(name: String, ext: String): String {
        val currentExt = name.substringAfterLast('.', "").lowercase(Locale.ROOT)
        return if (currentExt in IMAGE_EXTENSIONS || currentExt in VIDEO_EXTENSIONS) {
            name
        } else {
            "$name.$ext"
        }
    }

    private fun sanitizeFileName(name: String): String {
        val cleaned = name.trim().replace(Regex("[/\\\\:*?\"<>|]"), "_")
        return cleaned.ifBlank { "memoria_${System.currentTimeMillis()}" }
    }

    private fun sanitizeFolderName(name: String): String {
        return name.trim().replace(Regex("[/\\\\:*?\"<>|]"), "_").trim('.')
    }

    private fun uniqueFileInDir(dir: File, name: String): File {
        val stem = name.substringBeforeLast('.', name)
        val ext = name.substringAfterLast('.', "")
        var idx = 1
        var target = File(dir, name)
        while (target.exists()) {
            val next = if (ext.isEmpty()) "${stem}_$idx" else "${stem}_$idx.$ext"
            target = File(dir, next)
            idx++
        }
        return target
    }

    private fun extractResultUris(data: Intent?): List<Uri> {
        val uris = LinkedHashSet<Uri>()
        if (data == null) return emptyList()
        data.data?.let { uris.add(it) }
        val clip = data.clipData
        if (clip != null) {
            for (i in 0 until clip.itemCount) {
                clip.getItemAt(i).uri?.let { uris.add(it) }
            }
        }
        return uris.toList()
    }

    private fun prepareTempDir(): File {
        val dir = File(activity.cacheDir, "import_tmp")
        if (dir.exists()) {
            cleanupTempDir(dir)
        }
        dir.mkdirs()
        return dir
    }

    private fun cleanupTempDir(dir: File) {
        try {
            dir.listFiles()?.forEach { it.delete() }
        } catch (_: Exception) {
        }
    }

    private fun emitProgress(
        source: String,
        processed: Int,
        total: Int,
        imported: Int,
        skipped: Int,
        failed: Int,
        currentName: String,
    ) {
        emitEvent(
            mapOf(
                "type" to "progress",
                "source" to source,
                "processed" to processed,
                "total" to total,
                "imported" to imported,
                "skipped" to skipped,
                "failed" to failed,
                "currentName" to currentName,
            ),
        )
    }

    private fun emitEvent(payload: Map<String, Any>) {
        activity.runOnUiThread {
            try {
                eventSink?.success(payload)
            } catch (_: Exception) {
            }
        }
    }

    private fun summaryMap(
        imported: Int,
        skipped: Int,
        failed: Int,
        total: Int,
        cancelled: Boolean,
        empty: Boolean,
    ): Map<String, Any> {
        return mapOf(
            "imported" to imported,
            "skipped" to skipped,
            "failed" to failed,
            "total" to total,
            "cancelled" to cancelled,
            "empty" to empty,
        )
    }

    @Suppress("DEPRECATION")
    private inline fun <reified T : android.os.Parcelable> getParcelableExtraCompat(
        intent: Intent,
        key: String,
    ): T? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(key, T::class.java)
        } else {
            intent.getParcelableExtra(key)
        }
    }

    @Suppress("DEPRECATION")
    private inline fun <reified T : android.os.Parcelable> getParcelableArrayListExtraCompat(
        intent: Intent,
        key: String,
    ): ArrayList<T>? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableArrayListExtra(key, T::class.java)
        } else {
            intent.getParcelableArrayListExtra(key)
        }
    }

    private enum class SaveOutcome {
        IMPORTED,
        SKIPPED,
        FAILED,
    }

    private data class UriMetadata(
        val displayName: String?,
        val mimeType: String?,
        val dateTakenMs: Long?,
    )

    private class TakeoutSidecarIndex(
        private val exactTimestamps: Map<String, Long>,
        private val dirEntries: Map<String, List<Pair<String, Long>>>,
        val mediaCount: Int,
    ) {
        fun findTimestampMs(entryName: String): Long? {
            val dirLower = entryName.substringBeforeLast('/', "").lowercase(Locale.ROOT)
            val fileLower = entryName.substringAfterLast('/').lowercase(Locale.ROOT)

            // 1. Exact match (<dir>/<filename>)
            exactTimestamps["$dirLower/$fileLower"]?.let { return it }

            // 2. Match edited duplicate against original (<name>-edited.ext -> <name>.ext)
            val stem = fileLower.substringBeforeLast('.', fileLower)
            val ext = fileLower.substringAfterLast('.', "")
            val strippedStem = stem.replace(EDITED_SUFFIX_REGEX, "")
            if (strippedStem != stem) {
                val origName = if (ext.isEmpty()) strippedStem else "$strippedStem.$ext"
                exactTimestamps["$dirLower/$origName"]?.let { return it }
            }

            // 3. Match stem without extension
            exactTimestamps["$dirLower/$stem"]?.let { return it }

            // 4. Prefix match for Google Takeout 46-char truncated JSON filenames
            val candidates = dirEntries[dirLower] ?: return null
            val prefixLen = minOf(fileLower.length, 46)
            if (prefixLen >= 16) {
                val prefix = fileLower.substring(0, prefixLen)
                for ((key, ts) in candidates) {
                    if (key.length >= 16 && (prefix.startsWith(key) || key.startsWith(prefix))) {
                        return ts
                    }
                }
            }
            return null
        }
    }
}
