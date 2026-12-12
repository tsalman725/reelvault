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
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.ConcurrentHashMap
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
    private val directVideoCache = ConcurrentHashMap<String, String>()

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
                            } catch (e: Throwable) {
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
                            } catch (e: Throwable) {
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
                            } catch (e: Throwable) {
                                mainHandler.post { result.success("Init error: ${e.javaClass.simpleName}") }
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
                            } catch (e: Throwable) {
                                mainHandler.post {
                                    result.error(
                                        "UPDATE_FAILED",
                                        friendlyErrorMessage(e),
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
        if (isInstagramUrl(url)) {
            val embedResult = runCatching { extractInstagramEmbed(url) }.getOrNull()
            if (embedResult != null) {
                return embedResult
            }
        }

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

        val cachedDirectUrl = directVideoCache[url]
        if (!cachedDirectUrl.isNullOrBlank()) {
            val directPath = runCatching { downloadDirectMp4(cachedDirectUrl, dir) }.getOrNull()
            if (directPath != null) {
                return directPath
            }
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

    private fun isInstagramUrl(url: String): Boolean {
        val lower = url.lowercase()
        return lower.contains("instagram.com") || lower.contains("instagr.am")
    }

    private fun extractInstagramEmbed(originalUrl: String): Map<String, Any?>? {
        val resolvedUrl = resolveRedirects(originalUrl)
        val shortcodeMatch = Regex("/(?:reel|reels|p|tv)/([A-Za-z0-9_-]+)").find(resolvedUrl)
            ?: return null
        val shortcode = shortcodeMatch.groupValues[1]
        val embedUrl = "https://www.instagram.com/p/$shortcode/embed/captioned/"

        val html = httpGetText(embedUrl) ?: return null
        val videoUrl = extractInstagramVideoUrl(html) ?: return null

        directVideoCache[originalUrl] = videoUrl

        val thumbnailUrl = extractJsonUrlField(html, "display_url")
            ?: extractJsonUrlField(html, "thumbnail_src")
            ?: Regex("""<img[^>]+class="EmbeddedMediaImage"[^>]+src="([^"]+)${'"'}""").find(html)
                ?.groupValues?.getOrNull(1)?.replace("&amp;", "&")
            ?: ""

        val uploader = Regex("""\\?"username\\?"\s*:\s*\\?"([^"\\]+)\\?${'"'}""").find(html)
            ?.groupValues?.getOrNull(1)
            ?: Regex("""class="UsernameText"[^>]*>([^<]+)<""").find(html)
                ?.groupValues?.getOrNull(1)?.trim()
            ?: "Instagram Creator"

        val title = Regex("""class="Caption"[^>]*>.*?<div[^>]*>(.*?)</div>""", RegexOption.DOT_MATCHES_ALL)
            .find(html)?.groupValues?.getOrNull(1)
            ?.replace(Regex("<[^>]+>"), " ")
            ?.replace(Regex("\\s+"), " ")
            ?.trim()
            ?.take(90)
            ?.ifBlank { null }
            ?: "Instagram Reel ($shortcode)"

        val height = Regex("""\\?"height\\?"\s*:\s*(\d+)""").find(html)
            ?.groupValues?.getOrNull(1)?.toIntOrNull() ?: 1080
        val width = Regex("""\\?"width\\?"\s*:\s*(\d+)""").find(html)
            ?.groupValues?.getOrNull(1)?.toIntOrNull() ?: 608
        val duration = Regex("""\\?"video_duration\\?"\s*:\s*([0-9.]+)""").find(html)
            ?.groupValues?.getOrNull(1)?.toDoubleOrNull()?.toInt() ?: 0

        return mapOf(
            "id" to shortcode,
            "platform" to "Instagram",
            "title" to title,
            "uploader" to uploader,
            "durationSeconds" to duration,
            "thumbnailUrl" to thumbnailUrl,
            "width" to width,
            "height" to height,
            "sourceUrl" to originalUrl
        )
    }

    private fun resolveRedirects(rawUrl: String): String {
        return runCatching {
            var current = rawUrl
            for (i in 0 until 5) {
                val conn = (URL(current).openConnection() as HttpURLConnection).apply {
                    instanceFollowRedirects = false
                    connectTimeout = 10000
                    readTimeout = 10000
                    setRequestProperty(
                        "User-Agent",
                        "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125.0.0.0 Mobile Safari/537.36"
                    )
                }
                val code = conn.responseCode
                val location = conn.getHeaderField("Location")
                conn.disconnect()
                if (code in 300..399 && !location.isNullOrBlank()) {
                    current = URL(URL(current), location).toString()
                } else {
                    break
                }
            }
            current
        }.getOrDefault(rawUrl)
    }

    private fun httpGetText(urlStr: String): String? {
        val conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            instanceFollowRedirects = true
            connectTimeout = 15000
            readTimeout = 15000
            setRequestProperty(
                "User-Agent",
                "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125.0.0.0 Mobile Safari/537.36"
            )
            setRequestProperty("Accept", "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8")
            setRequestProperty("Accept-Language", "en-US,en;q=0.9")
        }
        return try {
            if (conn.responseCode !in 200..299) return null
            conn.inputStream.bufferedReader().use { it.readText() }
        } finally {
            conn.disconnect()
        }
    }

    private fun extractInstagramVideoUrl(html: String): String? {
        extractJsonUrlField(html, "video_url")?.let { return it }
        val videoTag = Regex("""<video[^>]+src="([^"]+)${'"'}""").find(html)?.groupValues?.getOrNull(1)
        if (!videoTag.isNullOrBlank()) {
            return unescapeUrl(videoTag)
        }
        return null
    }

    private fun extractJsonUrlField(html: String, field: String): String? {
        val pattern = Regex("""\\?"$field\\?"\s*:\s*\\?"(https?:[^"\\]*(?:\\.[^"\\]*)*)\\?${'"'}""")
        val raw = pattern.find(html)?.groupValues?.getOrNull(1) ?: return null
        val cleaned = unescapeUrl(raw)
        return if (cleaned.startsWith("http")) cleaned else null
    }

    private fun unescapeUrl(raw: String): String {
        return raw
            .replace("\\\\u0026", "&")
            .replace("\\u0026", "&")
            .replace("\\\\/", "/")
            .replace("\\/", "/")
            .replace("&amp;", "&")
            .trim()
    }

    private fun downloadDirectMp4(videoUrl: String, dir: File): String {
        emitProgress(-1f, "Downloading Instagram Reel...")
        val outFile = File(dir, "reel_${System.currentTimeMillis()}.mp4")
        val conn = (URL(videoUrl).openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            instanceFollowRedirects = true
            connectTimeout = 15000
            readTimeout = 30000
            setRequestProperty(
                "User-Agent",
                "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125.0.0.0 Mobile Safari/537.36"
            )
            setRequestProperty("Referer", "https://www.instagram.com/")
        }

        try {
            if (conn.responseCode !in 200..299) {
                throw IllegalStateException("Instagram CDN returned HTTP ${conn.responseCode}")
            }
            val totalBytes = conn.contentLengthLong
            var downloaded = 0L
            conn.inputStream.use { input ->
                FileOutputStream(outFile).use { output ->
                    val buffer = ByteArray(16 * 1024)
                    while (true) {
                        val read = input.read(buffer)
                        if (read == -1) break
                        output.write(buffer, 0, read)
                        downloaded += read
                        if (totalBytes > 0) {
                            val pct = (downloaded * 100f / totalBytes).coerceIn(0f, 100f)
                            emitProgress(pct, "Downloading ${pct.toInt()}%")
                        }
                    }
                }
            }
            if (!outFile.exists() || outFile.length() < 4096L) {
                outFile.delete()
                throw IllegalStateException("Downloaded file was incomplete.")
            }
            emitProgress(100f, "Saving to Gallery...")
            return outFile.absolutePath
        } finally {
            conn.disconnect()
        }
    }

    private fun friendlyErrorMessage(e: Throwable): String {
        val raw = e.message ?: e.javaClass.simpleName
        return when {
            raw.contains("403", ignoreCase = true) && raw.contains("github", ignoreCase = true) ->
                "GitHub API rate limit reached on this network. Try again on mobile data or later."
            raw.contains("rate-limit", ignoreCase = true) ->
                "Instagram temporarily rate-limited this IP. Wait a minute or switch between Wi-Fi and mobile data."
            raw.contains("login", ignoreCase = true) ||
                raw.contains("private", ignoreCase = true) ->
                "Instagram requested login for this link. Make sure the Reel is public (or try switching Wi-Fi/mobile data)."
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
