package com.reelvault.reelvault

import android.Manifest
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val shareChannelName = "com.reelvault/share"
    private val mediaChannelName = "com.reelvault/media"
    private val backgroundChannelName = "com.reelvault/background"

    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    private var shareChannel: MethodChannel? = null
    private var pendingSharedText: String? = null
    private var askedForNotifications = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleShareIntent(intent, notifyFlutter = false)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleShareIntent(intent, notifyFlutter = true)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        shareChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, shareChannelName)
        shareChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialSharedText" -> {
                    val text = pendingSharedText
                    pendingSharedText = null
                    result.success(text)
                }
                else -> result.notImplemented()
            }
        }

        val backgroundChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, backgroundChannelName)
        backgroundChannel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "show" -> {
                        requestNotificationPermission()
                        DownloadService.show(
                            applicationContext,
                            title = call.argument<String>("title") ?: "ReelVault",
                            text = call.argument<String>("text") ?: "",
                            progress = call.argument<Int>("progress") ?: -1
                        )
                        result.success(null)
                    }
                    "stop" -> {
                        DownloadService.stop(applicationContext)
                        result.success(null)
                    }
                    "moveToBack" -> {
                        moveTaskToBack(true)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: RuntimeException) {
                result.error("BACKGROUND_FAILED", e.message, null)
            }
        }
        DownloadService.onCancelRequested = {
            backgroundChannel.invokeMethod("onCancelRequested", null)
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, mediaChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveMedia" -> {
                        val sourcePath = call.argument<String>("sourcePath")
                        val displayName = call.argument<String>("displayName")
                        val isAudio = call.argument<Boolean>("isAudio") ?: false
                        if (sourcePath.isNullOrBlank() || displayName.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "sourcePath and displayName are required.", null)
                            return@setMethodCallHandler
                        }
                        executor.execute {
                            try {
                                val contentUri = saveToMediaStore(File(sourcePath), displayName, isAudio)
                                mainHandler.post { result.success(contentUri) }
                            } catch (e: Throwable) {
                                mainHandler.post {
                                    result.error("SAVE_FAILED", e.message ?: "Failed to save media.", null)
                                }
                            }
                        }
                    }

                    "openMedia" -> {
                        val uriString = call.argument<String>("uri")
                        val mimeType = call.argument<String>("mimeType") ?: "video/mp4"
                        if (uriString.isNullOrBlank()) {
                            result.error("INVALID_URI", "Media URI is required.", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val uri = Uri.parse(uriString)
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, mimeType)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(Intent.createChooser(intent, "Open with"))
                            result.success(true)
                        } catch (e: Throwable) {
                            result.error("OPEN_FAILED", e.message ?: "Could not open file.", null)
                        }
                    }

                    "shareMedia" -> {
                        val uriString = call.argument<String>("uri")
                        val mimeType = call.argument<String>("mimeType") ?: "video/mp4"
                        if (uriString.isNullOrBlank()) {
                            result.error("INVALID_URI", "Media URI is required.", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val uri = Uri.parse(uriString)
                            val intent = Intent(Intent.ACTION_SEND).apply {
                                type = mimeType
                                putExtra(Intent.EXTRA_STREAM, uri)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            startActivity(Intent.createChooser(intent, "Share via"))
                            result.success(true)
                        } catch (e: Throwable) {
                            result.error("SHARE_FAILED", e.message ?: "Could not share file.", null)
                        }
                    }

                    "deleteMedia" -> {
                        val uriString = call.argument<String>("uri")
                        if (uriString.isNullOrBlank()) {
                            result.success(true)
                            return@setMethodCallHandler
                        }
                        executor.execute {
                            runCatching {
                                val uri = Uri.parse(uriString)
                                if (uri.scheme == "content") {
                                    applicationContext.contentResolver.delete(uri, null, null)
                                } else {
                                    File(uri.path ?: uriString).delete()
                                }
                            }
                            mainHandler.post { result.success(true) }
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    /** The progress notification needs permission on Android 13+. Downloads work without it. */
    private fun requestNotificationPermission() {
        if (askedForNotifications || Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        askedForNotifications = true
        val permission = Manifest.permission.POST_NOTIFICATIONS
        if (checkSelfPermission(permission) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(permission), NOTIFICATION_PERMISSION_REQUEST)
        }
    }

    private fun handleShareIntent(intent: Intent?, notifyFlutter: Boolean) {
        if (intent?.action == Intent.ACTION_SEND && intent.type == "text/plain") {
            val sharedText = intent.getStringExtra(Intent.EXTRA_TEXT)
            if (!sharedText.isNullOrBlank()) {
                if (notifyFlutter && shareChannel != null) {
                    mainHandler.post {
                        shareChannel?.invokeMethod("onSharedText", sharedText)
                    }
                } else {
                    pendingSharedText = sharedText
                }
            }
        }
    }

    private fun saveToMediaStore(sourceFile: File, displayName: String, isAudio: Boolean): String {
        if (!sourceFile.exists()) {
            throw IllegalStateException("Downloaded file not found.")
        }
        val mimeType = if (isAudio) "audio/mpeg" else "video/mp4"

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val collection = if (isAudio) {
                MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
            } else {
                MediaStore.Video.Media.EXTERNAL_CONTENT_URI
            }
            val relativePath = if (isAudio) {
                "${Environment.DIRECTORY_MUSIC}/ReelVault"
            } else {
                "${Environment.DIRECTORY_MOVIES}/ReelVault"
            }
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, displayName)
                put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
                put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val resolver = applicationContext.contentResolver
            val uri = resolver.insert(collection, values)
                ?: throw IllegalStateException("Could not create media entry in $relativePath.")

            resolver.openOutputStream(uri)?.use { out ->
                FileInputStream(sourceFile).use { input ->
                    input.copyTo(out)
                }
            } ?: throw IllegalStateException("Could not write downloaded file.")

            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            return uri.toString()
        } else {
            val baseDir = Environment.getExternalStoragePublicDirectory(
                if (isAudio) Environment.DIRECTORY_MUSIC else Environment.DIRECTORY_MOVIES
            )
            val destDir = File(baseDir, "ReelVault")
            if (!destDir.exists()) destDir.mkdirs()
            val destFile = File(destDir, displayName)
            sourceFile.copyTo(destFile, overwrite = true)
            return Uri.fromFile(destFile).toString()
        }
    }

    override fun onDestroy() {
        // Downloads run in this activity's Flutter engine, so they end with it.
        DownloadService.onCancelRequested = null
        DownloadService.stop(applicationContext)
        executor.shutdown()
        super.onDestroy()
    }

    private companion object {
        const val NOTIFICATION_PERMISSION_REQUEST = 1
    }
}
