package com.reelvault.reelvault

import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import com.yausername.ffmpeg.FFmpeg
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val extractorChannelName = "com.reelvault/extractor"
    private val progressChannelName = "com.reelvault/download_progress"
    private val shareChannelName = "com.reelvault/share"

    private val executor = Executors.newCachedThreadPool()
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    private var engineInitialized = false
    private val initLock = Any()

    private var shareChannel: MethodChannel? = null
    private var progressSink: EventChannel.EventSink? = null
    private var pendingSharedText: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleShareIntent(intent, notifyFlutter = false)
        executor.execute {
            runCatching { ensureEngineInitialized() }
        }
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

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, progressChannelName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    progressSink = events
                }

                override fun onCancel(arguments: Any?) {
                    progressSink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, extractorChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "extractInfo" -> {
                        val url = call.argument<String>("url")
                        if (url.isNullOrBlank()) {
                            result.error("INVALID_URL", "Reel URL is required.", null)
                            return@setMethodCallHandler
                        }
                        executor.execute {
                            try {
                                ensureEngineInitialized()
                                val info = extractReelMetadata(url)
                                mainHandler.post { result.success(info) }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error(
                                        "EXTRACT_FAILED",
                                        friendlyErrorMessage(e),
                                        null
                                    )
                                }
                            }
                        }
                    }

                    "downloadReel" -> {
                        val url = call.argument<String>("url")
                        val outputDir = call.argument<String>("outputDir")
                        val maxHeight = call.argument<Int>("maxHeight") ?: 1080
                        if (url.isNullOrBlank() || outputDir.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "URL and outputDir are required.", null)
                            return@setMethodCallHandler
                        }
                        executor.execute {
                            try {
                                ensureEngineInitialized()
                                val filePath = downloadReelToFile(url, outputDir, maxHeight)
                                mainHandler.post { result.success(filePath) }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error(
                                        "DOWNLOAD_FAILED",
                                        friendlyErrorMessage(e),
                                        null
                                    )
                                }
                            }
                        }
                    }

                    "getEngineVersion" -> {
                        executor.execute {
                            try {
                                ensureEngineInitialized()
                                val version = YoutubeDL.getInstance().version(applicationContext) ?: "Unknown"
                                mainHandler.post { result.success(version) }
                            } catch (e: Exception) {
                                mainHandler.post { result.success("Not initialized") }
                            }
                        }
                    }

                    "updateYtDlp" -> {
                        executor.execute {
                            try {
                                ensureEngineInitialized()
                                val status = YoutubeDL.getInstance().updateYoutubeDL(
                                    applicationContext,
                                    YoutubeDL.UpdateChannel.STABLE
                                )
                                val message = when (status) {
                                    YoutubeDL.UpdateStatus.DONE -> "yt-dlp updated to the latest version."
                                    YoutubeDL.UpdateStatus.ALREADY_UP_TO_DATE -> "yt-dlp is already up to date."
                                    else -> "Update check completed."
                                }
                                mainHandler.post { result.success(message) }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error(
                                        "UPDATE_FAILED",
                                        e.message ?: "Could not update yt-dlp.",
                                        null
                                    )
                                }
                            }
                        }
                    }

                    else -> result.notImplemented()
                }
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

    private fun ensureEngineInitialized() {
        if (engineInitialized) return
        synchronized(initLock) {
            if (engineInitialized) return
            YoutubeDL.getInstance().init(applicationContext)
            FFmpeg.getInstance().init(applicationContext)
            engineInitialized = true
        }
    }

    private fun extractReelMetadata(url: String): Map<String, Any?> {
        val request = YoutubeDLRequest(url)
        request.addOption("--dump-single-json")
        request.addOption("--no-warnings")
        request.addOption("--no-playlist")

        val response = YoutubeDL.getInstance().execute(request)
        val stdout = response.out.trim()
        if (stdout.isEmpty()) {
            throw IllegalStateException("Could not read metadata for this Reel. Make sure it is public.")
        }

        val json = JSONObject(stdout)
        var bestHeight = json.optInt("height", 0)
        var bestWidth = json.optInt("width", 0)

        val formats = json.optJSONArray("formats")
        if (formats != null) {
            var maxUnder1080 = 0
            var matchingWidth = 0
            for (i in 0 until formats.length()) {
                val fmt = formats.optJSONObject(i) ?: continue
                val vcodec = fmt.optString("vcodec", "none")
                if (vcodec == "none") continue
                val h = fmt.optInt("height", 0)
                val w = fmt.optInt("width", 0)
                if (h in 1..1080 && h > maxUnder1080) {
                    maxUnder1080 = h
                    matchingWidth = w
                }
            }
            if (maxUnder1080 > 0) {
                bestHeight = maxUnder1080
                bestWidth = matchingWidth
            }
        }

        val durationSeconds = json.optDouble("duration", 0.0).toInt()
        val id = json.optString("id", "reel")
        val title = json.optString("title", "").ifBlank {
            json.optString("description", "Untitled Reel").take(80)
        }
        val uploader = json.optString("uploader", "").ifBlank {
            json.optString("channel", "Unknown Creator")
        }
        val thumbnail = json.optString("thumbnail", "")
        val extractorKey = json.optString("extractor_key", url)

        return mapOf(
            "id" to id,
            "platform" to extractorKey,
            "title" to title,
            "uploader" to uploader,
            "durationSeconds" to durationSeconds,
            "thumbnailUrl" to thumbnail,
            "width" to bestWidth,
            "height" to bestHeight,
            "sourceUrl" to url
        )
    }

    private fun downloadReelToFile(url: String, outputDir: String, maxHeight: Int): String {
        val dir = File(outputDir)
        if (!dir.exists()) {
            dir.mkdirs()
        }

        val prefix = "reel_${System.currentTimeMillis()}"
        val outputTemplate = File(dir, "$prefix.%(ext)s").absolutePath
        val formatSelector =
            "bv*[height<=$maxHeight][ext=mp4]+ba[ext=m4a]/b[height<=$maxHeight][ext=mp4]/bv*[height<=$maxHeight]+ba/b[height<=$maxHeight]/best"

        val request = YoutubeDLRequest(url)
        request.addOption("-f", formatSelector)
        request.addOption("--merge-output-format", "mp4")
        request.addOption("--no-playlist")
        request.addOption("--no-warnings")
        request.addOption("-o", outputTemplate)

        emitProgress(-1f, "Downloading up to ${maxHeight}p...")

        YoutubeDL.getInstance().execute(request, prefix) { progress, etaInSeconds, line ->
            val status = when {
                line.contains("[Merger]", ignoreCase = true) ||
                    line.contains("ffmpeg", ignoreCase = true) ->
                    "Merging 1080p video & audio..."
                progress >= 0f -> {
                    val etaPart = if (etaInSeconds > 0) " • ${etaInSeconds}s left" else ""
                    "Downloading ${progress.toInt()}%$etaPart"
                }
                else -> "Preparing stream..."
            }
            emitProgress(progress, status)
        }

        val producedFile = dir.listFiles()
            ?.firstOrNull { it.isFile && it.name.startsWith(prefix) && !it.name.endsWith(".part") }
            ?: throw IllegalStateException("Download completed, but output MP4 file was not found.")

        emitProgress(100f, "Saving to Gallery...")
        return producedFile.absolutePath
    }

    private fun emitProgress(progress: Float, status: String) {
        mainHandler.post {
            progressSink?.success(
                mapOf(
                    "progress" to progress.toDouble(),
                    "status" to status
                )
            )
        }
    }

    private fun friendlyErrorMessage(e: Exception): String {
        val raw = e.message ?: "Unexpected extraction error."
        return when {
            raw.contains("login", ignoreCase = true) ||
                raw.contains("private", ignoreCase = true) ->
                "This Reel appears to be private or requires login. Only public Reels can be downloaded."
            raw.contains("Unsupported URL", ignoreCase = true) ->
                "Unsupported link. Please paste a direct Facebook or Instagram Reel URL."
            else -> raw.lines().lastOrNull { it.isNotBlank() } ?: raw
        }
    }

    override fun onDestroy() {
        executor.shutdown()
        super.onDestroy()
    }
}
