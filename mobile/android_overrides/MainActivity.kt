package com.reelvault.reelvault

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    private var openChannel: MethodChannel? = null
    private var playerBridge: PlayerBridge? = null
    private var pendingLink: String? = null
    private var pendingClipId: String? = null
    private var askedForNotifications = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Reopening from the recent apps list delivers the old intent again.
        val isReplay = intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (savedInstanceState == null && !isReplay) handleIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent)
        // Flutter is already running, so tell it to collect what was just stored.
        openChannel?.invokeMethod("onOpenRequest", null)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        setUpOpenChannel(messenger)
        setUpBackgroundChannel(messenger)
        setUpLibraryChannel(messenger)
        MethodChannel(messenger, "com.reelvault/media").setMethodCallHandler(::handleMediaCall)
        playerBridge = PlayerBridge(applicationContext, flutterEngine.renderer, messenger) { on ->
            if (on) {
                window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            } else {
                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }
        }
    }

    private fun handleIntent(intent: Intent) {
        intent.getStringExtra(EXTRA_CLIP_ID)?.let { pendingClipId = it }
        if (intent.action == Intent.ACTION_SEND) {
            pendingLink = intent.getStringExtra(Intent.EXTRA_TEXT)
        }
    }

    /** Links and clips that another screen asked the app to open. */
    private fun setUpOpenChannel(messenger: BinaryMessenger) {
        openChannel = MethodChannel(messenger, "com.reelvault/open").apply {
            setMethodCallHandler { call, result ->
                if (call.method == "takeRequest") {
                    result.success(mapOf("link" to pendingLink, "clipId" to pendingClipId))
                    pendingLink = null
                    pendingClipId = null
                } else {
                    result.notImplemented()
                }
            }
        }
    }

    private fun setUpBackgroundChannel(messenger: BinaryMessenger) {
        val channel = MethodChannel(messenger, "com.reelvault/background")
        channel.setMethodCallHandler { call, result ->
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
            channel.invokeMethod("onCancelRequested", null)
        }
    }

    private fun setUpLibraryChannel(messenger: BinaryMessenger) {
        MethodChannel(messenger, "com.reelvault/library").setMethodCallHandler { call, result ->
            when (call.method) {
                "describe" -> inBackground(result, "DESCRIBE_FAILED") {
                    MediaFiles.describe(
                        applicationContext,
                        Uri.parse(call.argument<String>("uri").orEmpty()),
                        call.argument<String>("coverPath")?.let { File(it) }
                    )
                }
                "configureQuickSave" -> {
                    QuickSaveStore.saveConfig(applicationContext, call.arguments as Map<*, *>)
                    result.success(null)
                }
                "quickSaves" -> result.success(QuickSaveStore.records(applicationContext))
                "removeQuickSaves" -> {
                    val ids = call.argument<List<String>>("ids").orEmpty()
                    QuickSaveStore.removeRecords(applicationContext, ids)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun handleMediaCall(call: MethodCall, result: MethodChannel.Result) {
        val uri = Uri.parse(call.argument<String>("uri").orEmpty())
        val mimeType = call.argument<String>("mimeType") ?: "video/mp4"
        when (call.method) {
            "saveMedia" -> inBackground(result, "SAVE_FAILED") {
                MediaFiles.save(
                    applicationContext,
                    File(call.argument<String>("sourcePath").orEmpty()),
                    call.argument<String>("displayName").orEmpty(),
                    call.argument<Boolean>("isAudio") ?: false
                )
            }
            "openMedia" -> startChooser(result, "Open with") {
                Intent(Intent.ACTION_VIEW)
                    .setDataAndType(uri, mimeType)
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            "shareMedia" -> startChooser(result, "Share via") {
                Intent(Intent.ACTION_SEND)
                    .setType(mimeType)
                    .putExtra(Intent.EXTRA_STREAM, uri)
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            "deleteMedia" -> inBackground(result, "DELETE_FAILED") {
                // A clip that is already gone counts as deleted.
                runCatching {
                    if (uri.scheme == "content") {
                        contentResolver.delete(uri, null, null)
                    } else {
                        File(uri.path.orEmpty()).delete()
                    }
                }
                true
            }
            else -> result.notImplemented()
        }
    }

    private fun startChooser(
        result: MethodChannel.Result,
        title: String,
        createIntent: () -> Intent
    ) {
        try {
            startActivity(Intent.createChooser(createIntent(), title))
            result.success(true)
        } catch (e: RuntimeException) {
            result.error("OPEN_FAILED", e.message ?: "Could not open the file.", null)
        }
    }

    private fun inBackground(
        result: MethodChannel.Result,
        errorCode: String,
        work: () -> Any?
    ) {
        executor.execute {
            try {
                val value = work()
                mainHandler.post { result.success(value) }
            } catch (e: Exception) {
                mainHandler.post { result.error(errorCode, e.message, null) }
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

    override fun onDestroy() {
        // Queued downloads run in this activity's Flutter engine, so they end with it.
        // Links saved by QuickSaveService are not affected.
        DownloadService.onCancelRequested = null
        DownloadService.stop(applicationContext)
        playerBridge?.dispose()
        playerBridge = null
        openChannel = null
        executor.shutdown()
        super.onDestroy()
    }

    companion object {
        private const val NOTIFICATION_PERMISSION_REQUEST = 1
        private const val EXTRA_CLIP_ID = "com.reelvault.extra.CLIP_ID"

        /** Opens the app at a saved clip. */
        fun openClip(context: Context, clipId: String): Intent =
            Intent(context, MainActivity::class.java)
                .putExtra(EXTRA_CLIP_ID, clipId)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)

        /** Opens the app with a link ready to save. */
        fun openLink(context: Context, text: String): Intent =
            Intent(context, MainActivity::class.java)
                .setAction(Intent.ACTION_SEND)
                .putExtra(Intent.EXTRA_TEXT, text)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }
}
