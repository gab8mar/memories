package com.gab8mar.memories

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ContentUris
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.exifinterface.media.ExifInterface
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.label.ImageLabeling
import com.google.mlkit.vision.label.defaults.ImageLabelerOptions
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class MainActivity : FlutterActivity() {
    private val searchExecutor = Executors.newSingleThreadExecutor()
    private var mediaImportManager: MediaImportManager? = null

    override fun onDestroy() {
        mediaImportManager?.dispose()
        mediaImportManager = null
        searchExecutor.shutdownNow()
        super.onDestroy()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        mediaImportManager?.handleIntent(intent)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (mediaImportManager?.onActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val importer = MediaImportManager(this)
        importer.attach(flutterEngine.dartExecutor.binaryMessenger)
        importer.handleIntent(intent)
        mediaImportManager = importer

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.gab8mar.memories/updater",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "getAbi" -> {
                    result.success(Build.SUPPORTED_ABIS.firstOrNull() ?: "arm64-v8a")
                }

                "canInstall" -> {
                    val allowed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        packageManager.canRequestPackageInstalls()
                    } else {
                        true
                    }
                    result.success(allowed)
                }

                "openInstallSettings" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        val intent = Intent(
                            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                            Uri.parse("package:$packageName"),
                        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(intent)
                    }
                    result.success(null)
                }

                "installApk" -> {
                    val path = call.argument<String>("path")
                    if (path.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "Missing APK path", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val file = File(path)
                        val uri = FileProvider.getUriForFile(
                            this,
                            "$packageName.fileprovider",
                            file,
                        )
                        val intent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, "application/vnd.android.package-archive")
                            addFlags(
                                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                    Intent.FLAG_ACTIVITY_NEW_TASK,
                            )
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("INSTALL_ERROR", e.message, null)
                    }
                }

                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.gab8mar.memories/media",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "copyExif" -> {
                    val srcPath = call.argument<String>("srcPath")
                    val dstPath = call.argument<String>("dstPath")
                    if (srcPath.isNullOrBlank() || dstPath.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "Missing srcPath or dstPath", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val srcExif = ExifInterface(srcPath)
                        val dstExif = ExifInterface(dstPath)
                        val tags = listOf(
                            ExifInterface.TAG_DATETIME_ORIGINAL,
                            ExifInterface.TAG_DATETIME_DIGITIZED,
                            ExifInterface.TAG_DATETIME,
                            ExifInterface.TAG_MAKE,
                            ExifInterface.TAG_MODEL,
                            ExifInterface.TAG_GPS_LATITUDE,
                            ExifInterface.TAG_GPS_LONGITUDE,
                            ExifInterface.TAG_GPS_LATITUDE_REF,
                            ExifInterface.TAG_GPS_LONGITUDE_REF,
                            ExifInterface.TAG_F_NUMBER,
                            ExifInterface.TAG_EXPOSURE_TIME,
                            ExifInterface.TAG_PHOTOGRAPHIC_SENSITIVITY,
                            ExifInterface.TAG_FOCAL_LENGTH,
                        )
                        for (tag in tags) {
                            val value = srcExif.getAttribute(tag)
                            if (value != null) {
                                dstExif.setAttribute(tag, value)
                            }
                        }
                        dstExif.setAttribute(
                            ExifInterface.TAG_ORIENTATION,
                            ExifInterface.ORIENTATION_NORMAL.toString(),
                        )
                        dstExif.saveAttributes()
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }

                "overwriteFile" -> {
                    val srcPath = call.argument<String>("srcPath")
                    val targetPath = call.argument<String>("targetPath")
                    if (srcPath.isNullOrBlank() || targetPath.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "Missing srcPath or targetPath", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val src = File(srcPath)
                        val target = File(targetPath)
                        src.copyTo(target, overwrite = true)
                        MediaScannerConnection.scanFile(
                            this,
                            arrayOf(target.absolutePath),
                            null,
                            null,
                        )
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }

                "copyToAlbum" -> {
                    val srcPath = call.argument<String>("srcPath")
                    val albumName = call.argument<String>("albumName")
                    if (srcPath.isNullOrBlank() || albumName.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "Missing srcPath or albumName", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val src = File(srcPath)
                        if (!src.exists()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val safeAlbum = albumName.trim().replace(Regex("[/\\\\:*?\"<>|]"), "_")
                        val picturesDir = Environment.getExternalStoragePublicDirectory(
                            Environment.DIRECTORY_PICTURES,
                        )
                        val targetDir = File(picturesDir, safeAlbum)
                        if (!targetDir.exists()) {
                            targetDir.mkdirs()
                        }
                        var target = File(targetDir, src.name)
                        if (target.exists()) {
                            val stem = src.nameWithoutExtension
                            val ext = src.extension
                            var idx = 1
                            while (target.exists()) {
                                val nextName = if (ext.isEmpty()) "${stem}_$idx" else "${stem}_$idx.$ext"
                                target = File(targetDir, nextName)
                                idx++
                            }
                        }
                        src.copyTo(target, overwrite = false)
                        MediaScannerConnection.scanFile(
                            this,
                            arrayOf(target.absolutePath),
                            null,
                            null,
                        )
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }

                "hasMediaPermission" -> {
                    val granted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        val hasImages = ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.READ_MEDIA_IMAGES,
                        ) == PackageManager.PERMISSION_GRANTED
                        val hasVideo = ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.READ_MEDIA_VIDEO,
                        ) == PackageManager.PERMISSION_GRANTED
                        val hasSelected =
                            Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE &&
                                ContextCompat.checkSelfPermission(
                                    this,
                                    Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED,
                                ) == PackageManager.PERMISSION_GRANTED
                        hasImages || hasVideo || hasSelected
                    } else {
                        ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.READ_EXTERNAL_STORAGE,
                        ) == PackageManager.PERMISSION_GRANTED
                    }
                    result.success(granted)
                }

                "requiresSystemDeletePrompt" -> {
                    result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.R)
                }

                "shareMedia" -> {
                    @Suppress("UNCHECKED_CAST")
                    val rawItems = call.argument<List<Map<String, Any?>>>("items") ?: emptyList()
                    val title = call.argument<String>("title")?.takeIf { it.isNotBlank() } ?: "Compartir"
                    val uris = ArrayList<Uri>()
                    val mimeTypes = ArrayList<String>()
                    var hasImage = false
                    var hasVideo = false

                    for (item in rawItems) {
                        val idStr = item["id"] as? String
                        val isVideo = item["isVideo"] as? Boolean ?: false
                        val declaredMime = (item["mimeType"] as? String)?.takeIf { it.isNotBlank() }
                        val path = (item["path"] as? String)?.takeIf { it.isNotBlank() }

                        var resolvedUri: Uri? = null
                        var resolvedMime: String? = null

                        val mediaId = idStr?.toLongOrNull()
                        if (mediaId != null) {
                            val baseUri = if (isVideo) {
                                MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                            } else {
                                MediaStore.Images.Media.EXTERNAL_CONTENT_URI
                            }
                            val candidate = ContentUris.withAppendedId(baseUri, mediaId)
                            val detectedType = try {
                                contentResolver.getType(candidate)
                            } catch (_: Exception) {
                                null
                            }
                            if (detectedType != null) {
                                resolvedUri = candidate
                                resolvedMime = detectedType
                            }
                        }

                        if (resolvedUri == null && path != null) {
                            val file = File(path)
                            if (file.exists()) {
                                resolvedUri = try {
                                    FileProvider.getUriForFile(
                                        this,
                                        "$packageName.fileprovider",
                                        file,
                                    )
                                } catch (_: IllegalArgumentException) {
                                    try {
                                        val shareDir = File(cacheDir, "shared_media")
                                        if (!shareDir.exists()) {
                                            shareDir.mkdirs()
                                        }
                                        val copied = File(shareDir, file.name)
                                        file.copyTo(copied, overwrite = true)
                                        FileProvider.getUriForFile(
                                            this,
                                            "$packageName.fileprovider",
                                            copied,
                                        )
                                    } catch (_: Exception) {
                                        null
                                    }
                                }
                                resolvedMime = declaredMime ?: if (isVideo) "video/*" else "image/*"
                            }
                        }

                        if (resolvedUri != null) {
                            uris.add(resolvedUri)
                            mimeTypes.add(resolvedMime ?: if (isVideo) "video/*" else "image/*")
                            if (isVideo) {
                                hasVideo = true
                            } else {
                                hasImage = true
                            }
                        }
                    }

                    if (uris.isEmpty()) {
                        result.error("NO_FILES", "No se encontraron archivos para compartir", null)
                        return@setMethodCallHandler
                    }

                    try {
                        val sendIntent = if (uris.size == 1) {
                            Intent(Intent.ACTION_SEND).apply {
                                type = mimeTypes[0]
                                putExtra(Intent.EXTRA_STREAM, uris[0])
                            }
                        } else {
                            Intent(Intent.ACTION_SEND_MULTIPLE).apply {
                                when {
                                    hasImage && hasVideo -> {
                                        type = "*/*"
                                        putExtra(
                                            Intent.EXTRA_MIME_TYPES,
                                            arrayOf("image/*", "video/*"),
                                        )
                                    }

                                    hasVideo -> type = "video/*"
                                    else -> type = "image/*"
                                }
                                putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
                            }
                        }

                        sendIntent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        val clip = ClipData.newUri(contentResolver, "shared_media", uris[0])
                        for (i in 1 until uris.size) {
                            clip.addItem(ClipData.Item(uris[i]))
                        }
                        sendIntent.clipData = clip

                        val chooser = Intent.createChooser(sendIntent, title)
                        startActivity(chooser)
                        result.success(true)
                    } catch (e: ActivityNotFoundException) {
                        result.error("SHARE_ERROR", e.message ?: "No hay apps disponibles para compartir", null)
                    } catch (e: Exception) {
                        result.error("SHARE_ERROR", e.message, null)
                    }
                }

                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.gab8mar.memories/search",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "analyzeImage" -> {
                    val path = call.argument<String>("path")
                    if (path.isNullOrBlank()) {
                        result.success(mapOf("ocrText" to "", "labels" to emptyList<String>()))
                        return@setMethodCallHandler
                    }
                    searchExecutor.execute {
                        val analysis = analyzeImageOnDevice(path)
                        runOnUiThread {
                            result.success(analysis)
                        }
                    }
                }

                else -> result.notImplemented()
            }
        }
    }

    private fun analyzeImageOnDevice(path: String): Map<String, Any> {
        val file = File(path)
        if (!file.exists()) {
            return mapOf("ocrText" to "", "labels" to emptyList<String>())
        }

        val boundsOpts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, boundsOpts)
        val rawW = boundsOpts.outWidth
        val rawH = boundsOpts.outHeight
        if (rawW <= 0 || rawH <= 0) {
            return mapOf("ocrText" to "", "labels" to emptyList<String>())
        }

        var inSampleSize = 1
        val maxSide = maxOf(rawW, rawH)
        while (maxSide / (inSampleSize * 2) >= 640) {
            inSampleSize *= 2
        }

        val decodeOpts = BitmapFactory.Options().apply {
            this.inSampleSize = inSampleSize
        }
        val bitmap = BitmapFactory.decodeFile(path, decodeOpts)
            ?: return mapOf("ocrText" to "", "labels" to emptyList<String>())

        try {
            val rotationDegrees = try {
                val exif = ExifInterface(path)
                when (
                    exif.getAttributeInt(
                        ExifInterface.TAG_ORIENTATION,
                        ExifInterface.ORIENTATION_NORMAL,
                    )
                ) {
                    ExifInterface.ORIENTATION_ROTATE_90 -> 90
                    ExifInterface.ORIENTATION_ROTATE_180 -> 180
                    ExifInterface.ORIENTATION_ROTATE_270 -> 270
                    else -> 0
                }
            } catch (_: Exception) {
                0
            }

            val inputImage = InputImage.fromBitmap(bitmap, rotationDegrees)
            val textClient = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
            val labelClient = ImageLabeling.getClient(
                ImageLabelerOptions.Builder()
                    .setConfidenceThreshold(0.55f)
                    .build(),
            )

            val ocrText = try {
                val res = Tasks.await(textClient.process(inputImage), 8, TimeUnit.SECONDS)
                res.text.trim()
            } catch (_: Exception) {
                ""
            }

            val labels = try {
                val res = Tasks.await(labelClient.process(inputImage), 8, TimeUnit.SECONDS)
                res.map { it.text.trim() }.filter { it.isNotEmpty() }
            } catch (_: Exception) {
                emptyList()
            }

            return mapOf(
                "ocrText" to ocrText,
                "labels" to labels,
            )
        } finally {
            bitmap.recycle()
        }
    }
}
