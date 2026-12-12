package com.gab8mar.memories

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.exifinterface.media.ExifInterface
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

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

                else -> result.notImplemented()
            }
        }
    }
}
