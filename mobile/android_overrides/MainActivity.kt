package com.reelvault.reelvault

import android.annotation.SuppressLint
import android.app.Dialog
import android.content.ContentValues
import android.content.Intent
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.view.Gravity
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import com.yausername.ffmpeg.FFmpeg
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.math.BigInteger
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference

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

    private fun igCookiesFile(): File = File(filesDir, "ig_cookies.txt")

    private fun hasValidInstagramCookies(): Boolean {
        val file = igCookiesFile()
        return file.exists() && file.length() > 30 && file.readText().contains("sessionid")
    }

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
                        val audioOnly = call.argument<Boolean>("audioOnly") ?: false
                        if (url.isNullOrBlank() || outputDir.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "URL and outputDir are required.", null)
                            return@setMethodCallHandler
                        }
                        executor.execute {
                            try {
                                ensureEngineInitialized()
                                if (audioOnly) {
                                    val savedName = downloadAudioAndSaveToMusic(url, outputDir)
                                    mainHandler.post { result.success(savedName) }
                                } else {
                                    val filePath = downloadReelToFile(url, outputDir, maxHeight)
                                    mainHandler.post { result.success(filePath) }
                                }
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

                    "hasInstagramSession" -> {
                        result.success(hasValidInstagramCookies())
                    }

                    "signInInstagram" -> {
                        mainHandler.post {
                            showInstagramLoginDialog(result)
                        }
                    }

                    "signOutInstagram" -> {
                        val file = igCookiesFile()
                        if (file.exists()) file.delete()
                        CookieManager.getInstance().removeAllCookies(null)
                        CookieManager.getInstance().flush()
                        result.success(true)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun showInstagramLoginDialog(pendingResult: MethodChannel.Result) {
        var replied = false
        fun finishWith(success: Boolean) {
            if (!replied) {
                replied = true
                pendingResult.success(success)
            }
        }

        val dialog = Dialog(this, android.R.style.Theme_Black_NoTitleBar_Fullscreen)
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            )
            setBackgroundColor(Color.parseColor("#0E0F14"))
        }

        val topBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(24, 20, 24, 20)
            setBackgroundColor(Color.parseColor("#171923"))
        }

        val titleView = TextView(this).apply {
            text = "Sign in to Instagram"
            setTextColor(Color.WHITE)
            textSize = 16f
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }

        val cancelBtn = Button(this).apply {
            text = "Cancel"
            setOnClickListener {
                dialog.dismiss()
                finishWith(false)
            }
        }

        val doneBtn = Button(this).apply {
            text = "Save"
            setOnClickListener {
                val saved = exportInstagramCookiesToFile()
                dialog.dismiss()
                finishWith(saved)
            }
        }

        topBar.addView(titleView)
        topBar.addView(cancelBtn)
        topBar.addView(doneBtn)

        val webView = WebView(this).apply {
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                0,
                1f
            )
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.databaseEnabled = true
            settings.userAgentString =
                "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125.0.0.0 Mobile Safari/537.36"
        }

        val cookieManager = CookieManager.getInstance()
        cookieManager.setAcceptCookie(true)
        cookieManager.setAcceptThirdPartyCookies(webView, true)

        webView.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(
                view: WebView?,
                request: WebResourceRequest?
            ): Boolean = false

            override fun onPageFinished(view: WebView?, url: String?) {
                super.onPageFinished(view, url)
                val cookies = cookieManager.getCookie("https://www.instagram.com") ?: ""
                if (cookies.contains("sessionid=")) {
                    if (exportInstagramCookiesToFile()) {
                        dialog.dismiss()
                        finishWith(true)
                    }
                }
            }
        }

        root.addView(topBar)
        root.addView(webView)
        dialog.setContentView(root)
        dialog.setOnCancelListener { finishWith(false) }
        dialog.setOnDismissListener {
            webView.destroy()
            finishWith(hasValidInstagramCookies())
        }

        webView.loadUrl("https://www.instagram.com/accounts/login/")
        dialog.show()
    }

    private fun exportInstagramCookiesToFile(): Boolean {
        val cookieManager = CookieManager.getInstance()
        cookieManager.flush()
        val rawCookies = cookieManager.getCookie("https://www.instagram.com") ?: return false
        if (!rawCookies.contains("sessionid=")) return false

        val sb = StringBuilder()
        sb.append("# Netscape HTTP Cookie File\n")
        for (pair in rawCookies.split(";")) {
            val trimmed = pair.trim()
            val eqIdx = trimmed.indexOf('=')
            if (eqIdx <= 0) continue
            val name = trimmed.substring(0, eqIdx).trim()
            val value = trimmed.substring(eqIdx + 1).trim()
            sb.append(".instagram.com\tTRUE\t/\tTRUE\t2147483647\t")
                .append(name)
                .append('\t')
                .append(value)
                .append('\n')
        }
        igCookiesFile().writeText(sb.toString())
        return hasValidInstagramCookies()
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

    private fun attachInstagramCookiesIfNeeded(request: YoutubeDLRequest, url: String) {
        if (isInstagramUrl(url) && hasValidInstagramCookies()) {
            request.addOption("--cookies", igCookiesFile().absolutePath)
        }
    }

    private fun extractReelMetadata(url: String): Map<String, Any?> {
        if (isInstagramUrl(url)) {
            val webViewResult = runCatching { extractInstagramViaWebView(url) }.getOrNull()
            if (webViewResult != null) {
                return webViewResult
            }
            if (hasValidInstagramCookies()) {
                val authResult = runCatching { extractInstagramAuthenticatedApi(url) }.getOrNull()
                if (authResult != null) {
                    return authResult
                }
            }
            val embedResult = runCatching { extractInstagramEmbed(url) }.getOrNull()
            if (embedResult != null) {
                return embedResult
            }
        }

        val request = YoutubeDLRequest(url)
        attachInstagramCookiesIfNeeded(request, url)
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
        attachInstagramCookiesIfNeeded(request, url)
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

    private fun downloadAudioAndSaveToMusic(url: String, outputDir: String): String {
        val dir = File(outputDir)
        if (!dir.exists()) {
            dir.mkdirs()
        }

        val prefix = "reel_audio_${System.currentTimeMillis()}"
        val outputTemplate = File(dir, "$prefix.%(ext)s").absolutePath

        val cachedDirectUrl = directVideoCache[url]
        val targetForYtDlp = if (!cachedDirectUrl.isNullOrBlank()) cachedDirectUrl else url

        val request = YoutubeDLRequest(targetForYtDlp)
        if (cachedDirectUrl.isNullOrBlank()) {
            attachInstagramCookiesIfNeeded(request, url)
        }
        request.addOption("-f", "bestaudio/best")
        request.addOption("-x")
        request.addOption("--audio-format", "mp3")
        request.addOption("--audio-quality", "0")
        request.addOption("--no-playlist")
        request.addOption("--no-warnings")
        request.addOption("-o", outputTemplate)

        emitProgress(-1f, "Downloading audio stream...")

        YoutubeDL.getInstance().execute(request, prefix) { progress, etaInSeconds, line ->
            val status = when {
                line.contains("[ExtractAudio]", ignoreCase = true) ||
                    line.contains("ffmpeg", ignoreCase = true) ->
                    "Converting audio to MP3..."
                progress >= 0f -> {
                    val etaPart = if (etaInSeconds > 0) " • ${etaInSeconds}s left" else ""
                    "Downloading audio ${progress.toInt()}%$etaPart"
                }
                else -> "Preparing audio..."
            }
            emitProgress(progress, status)
        }

        val producedFile = dir.listFiles()
            ?.firstOrNull { it.isFile && it.name.startsWith(prefix) && !it.name.endsWith(".part") }
            ?: throw IllegalStateException("Audio download finished, but output MP3 file was not found.")

        emitProgress(100f, "Saving to Music/ReelVault...")
        val displayName = "ReelVault_${System.currentTimeMillis()}.mp3"
        saveAudioToMediaStore(producedFile, displayName)
        producedFile.delete()
        return displayName
    }

    private fun saveAudioToMediaStore(sourceFile: File, displayName: String) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Audio.Media.DISPLAY_NAME, displayName)
                put(MediaStore.Audio.Media.MIME_TYPE, "audio/mpeg")
                put(MediaStore.Audio.Media.RELATIVE_PATH, "${Environment.DIRECTORY_MUSIC}/ReelVault")
                put(MediaStore.Audio.Media.IS_PENDING, 1)
            }
            val resolver = applicationContext.contentResolver
            val uri = resolver.insert(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Could not create audio file in Music/ReelVault.")

            resolver.openOutputStream(uri)?.use { out ->
                FileInputStream(sourceFile).use { input ->
                    input.copyTo(out)
                }
            } ?: throw IllegalStateException("Could not open audio output stream.")

            values.clear()
            values.put(MediaStore.Audio.Media.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
        } else {
            val musicDir = File(
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MUSIC),
                "ReelVault"
            )
            if (!musicDir.exists()) musicDir.mkdirs()
            sourceFile.copyTo(File(musicDir, displayName), overwrite = true)
        }
    }

    private fun isInstagramUrl(url: String): Boolean {
        val lower = url.lowercase()
        return lower.contains("instagram.com") || lower.contains("instagr.am")
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun extractInstagramViaWebView(originalUrl: String): Map<String, Any?>? {
        val latch = CountDownLatch(1)
        val resultRef = AtomicReference<Map<String, Any?>?>(null)
        val webViewRef = AtomicReference<WebView?>(null)

        val jsExtractor = """
            (function() {
              function findVideoInObj(obj, depth) {
                if (!obj || depth > 14) return null;
                if (Array.isArray(obj)) {
                  for (var i = 0; i < obj.length; i++) {
                    var r = findVideoInObj(obj[i], depth + 1);
                    if (r) return r;
                  }
                  return null;
                }
                if (typeof obj === 'object') {
                  if (Array.isArray(obj.video_versions) && obj.video_versions.length > 0 && obj.video_versions[0].url) {
                    var best = obj.video_versions[0];
                    for (var j = 1; j < obj.video_versions.length; j++) {
                      var v = obj.video_versions[j];
                      if (v && v.url && (v.height || 0) > (best.height || 0) && (v.height || 0) <= 1920) {
                        best = v;
                      }
                    }
                    var thumb = '';
                    if (obj.image_versions2 && obj.image_versions2.candidates && obj.image_versions2.candidates[0]) {
                      thumb = obj.image_versions2.candidates[0].url || '';
                    }
                    var user = (obj.user && obj.user.username) ? obj.user.username : '';
                    var cap = (obj.caption && obj.caption.text) ? obj.caption.text : '';
                    return {
                      videoUrl: best.url,
                      width: best.width || 1080,
                      height: best.height || 1920,
                      thumbnailUrl: thumb,
                      uploader: user,
                      title: cap,
                      duration: obj.video_duration || 0
                    };
                  }
                  if (typeof obj.video_url === 'string' && obj.video_url.indexOf('http') === 0) {
                    return {
                      videoUrl: obj.video_url,
                      width: (obj.dimensions && obj.dimensions.width) || 1080,
                      height: (obj.dimensions && obj.dimensions.height) || 1920,
                      thumbnailUrl: obj.display_url || obj.thumbnail_src || '',
                      uploader: (obj.owner && obj.owner.username) || '',
                      title: '',
                      duration: obj.video_duration || 0
                    };
                  }
                  var keys = Object.keys(obj);
                  for (var k = 0; k < keys.length; k++) {
                    var res = findVideoInObj(obj[keys[k]], depth + 1);
                    if (res) return res;
                  }
                }
                return null;
              }

              var attempts = 0;
              function scan() {
                attempts++;
                try {
                  var scripts = document.querySelectorAll('script[type="application/json"]');
                  for (var i = 0; i < scripts.length; i++) {
                    var txt = scripts[i].textContent || '';
                    if (txt.indexOf('video_versions') === -1 && txt.indexOf('video_url') === -1) continue;
                    try {
                      var parsed = JSON.parse(txt);
                      var found = findVideoInObj(parsed, 0);
                      if (found && found.videoUrl) {
                        ReelVaultBridge.onFound(JSON.stringify(found));
                        return;
                      }
                    } catch (e) {}
                  }
                  var vid = document.querySelector('video');
                  if (vid && vid.src && vid.src.indexOf('http') === 0) {
                    var ogImg = document.querySelector('meta[property="og:image"]');
                    var ogTitle = document.querySelector('meta[property="og:title"]');
                    ReelVaultBridge.onFound(JSON.stringify({
                      videoUrl: vid.src,
                      width: vid.videoWidth || 1080,
                      height: vid.videoHeight || 1920,
                      thumbnailUrl: ogImg ? ogImg.content : '',
                      uploader: 'Instagram Creator',
                      title: ogTitle ? ogTitle.content : 'Instagram Reel',
                      duration: Math.round(vid.duration || 0)
                    }));
                    return;
                  }
                } catch (err) {}
                if (attempts < 10) {
                  setTimeout(scan, 800);
                }
              }
              scan();
            })();
        """.trimIndent()

        mainHandler.post {
            try {
                val wv = WebView(this@MainActivity).apply {
                    settings.javaScriptEnabled = true
                    settings.domStorageEnabled = true
                    settings.databaseEnabled = true
                    settings.mediaPlaybackRequiresUserGesture = true
                    settings.userAgentString =
                        "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125.0.0.0 Mobile Safari/537.36"
                }
                webViewRef.set(wv)

                val cookieManager = CookieManager.getInstance()
                cookieManager.setAcceptCookie(true)
                cookieManager.setAcceptThirdPartyCookies(wv, true)

                wv.addJavascriptInterface(object {
                    @JavascriptInterface
                    fun onFound(jsonStr: String) {
                        if (resultRef.get() != null) return
                        runCatching {
                            val obj = JSONObject(jsonStr)
                            val videoUrl = obj.optString("videoUrl", "")
                            if (videoUrl.startsWith("http")) {
                                directVideoCache[originalUrl] = videoUrl
                                val shortcode = Regex("/(?:reel|reels|p|tv)/([A-Za-z0-9_-]+)")
                                    .find(originalUrl)?.groupValues?.getOrNull(1) ?: "ig_reel"
                                val title = obj.optString("title", "")
                                    .replace(Regex("\\s+"), " ")
                                    .trim()
                                    .take(90)
                                    .ifBlank { "Instagram Reel ($shortcode)" }
                                val uploader = obj.optString("uploader", "")
                                    .trim()
                                    .ifBlank { "Instagram Creator" }
                                resultRef.compareAndSet(
                                    null,
                                    mapOf(
                                        "id" to shortcode,
                                        "platform" to "Instagram",
                                        "title" to title,
                                        "uploader" to uploader,
                                        "durationSeconds" to obj.optDouble("duration", 0.0).toInt(),
                                        "thumbnailUrl" to obj.optString("thumbnailUrl", ""),
                                        "width" to obj.optInt("width", 1080),
                                        "height" to obj.optInt("height", 1920),
                                        "sourceUrl" to originalUrl
                                    )
                                )
                                latch.countDown()
                            }
                        }
                    }
                }, "ReelVaultBridge")

                wv.webViewClient = object : WebViewClient() {
                    override fun shouldOverrideUrlLoading(
                        view: WebView?,
                        request: WebResourceRequest?
                    ): Boolean = false

                    override fun onPageFinished(view: WebView?, url: String?) {
                        super.onPageFinished(view, url)
                        view?.evaluateJavascript(jsExtractor, null)
                    }
                }

                wv.loadUrl(originalUrl)
            } catch (_: Throwable) {
                latch.countDown()
            }
        }

        latch.await(15, TimeUnit.SECONDS)

        mainHandler.post {
            runCatching {
                webViewRef.getAndSet(null)?.let { wv ->
                    wv.stopLoading()
                    wv.removeJavascriptInterface("ReelVaultBridge")
                    wv.destroy()
                }
            }
        }

        return resultRef.get()
    }

    private fun readSavedInstagramCookieHeader(): String? {
        val liveCookies = runCatching {
            CookieManager.getInstance().getCookie("https://www.instagram.com")
        }.getOrNull()
        if (!liveCookies.isNullOrBlank() && liveCookies.contains("sessionid=")) {
            return liveCookies
        }
        val file = igCookiesFile()
        if (!file.exists()) return null
        val pairs = file.readLines()
            .filter { it.isNotBlank() && !it.startsWith("#") }
            .mapNotNull { line ->
                val parts = line.split("\t")
                if (parts.size >= 7) "${parts[5]}=${parts[6]}" else null
            }
        return if (pairs.isNotEmpty()) pairs.joinToString("; ") else null
    }

    private fun shortcodeToMediaId(shortcode: String): String {
        val alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
        var id = BigInteger.ZERO
        val base = BigInteger.valueOf(64)
        for (ch in shortcode) {
            val idx = alphabet.indexOf(ch)
            if (idx < 0) break
            id = id.multiply(base).add(BigInteger.valueOf(idx.toLong()))
        }
        return id.toString()
    }

    private fun extractInstagramAuthenticatedApi(originalUrl: String): Map<String, Any?>? {
        val cookieHeader = readSavedInstagramCookieHeader() ?: return null
        val csrfToken = Regex("csrftoken=([^;\\s]+)").find(cookieHeader)?.groupValues?.getOrNull(1) ?: ""

        val resolvedUrl = resolveRedirects(originalUrl, cookieHeader)
        val shortcodeMatch = Regex("/(?:reel|reels|p|tv)/([A-Za-z0-9_-]+)").find(resolvedUrl)
            ?: return null
        val shortcode = shortcodeMatch.groupValues[1]
        val mediaId = shortcodeToMediaId(shortcode)

        val apiUrl = "https://www.instagram.com/api/v1/media/$mediaId/info/"
        val conn = (URL(apiUrl).openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            instanceFollowRedirects = true
            connectTimeout = 15000
            readTimeout = 15000
            setRequestProperty(
                "User-Agent",
                "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125.0.0.0 Mobile Safari/537.36"
            )
            setRequestProperty("Cookie", cookieHeader)
            setRequestProperty("X-IG-App-ID", "936619743392459")
            setRequestProperty("X-Requested-With", "XMLHttpRequest")
            setRequestProperty("Accept", "*/*")
            setRequestProperty("Referer", "https://www.instagram.com/reel/$shortcode/")
            if (csrfToken.isNotBlank()) {
                setRequestProperty("X-CSRFToken", csrfToken)
            }
        }

        val body = try {
            if (conn.responseCode !in 200..299) return null
            conn.inputStream.bufferedReader().use { it.readText() }
        } finally {
            conn.disconnect()
        }

        val root = JSONObject(body)
        val items = root.optJSONArray("items") ?: return null
        if (items.length() == 0) return null
        val item = items.getJSONObject(0)

        val videoVersions = item.optJSONArray("video_versions") ?: return null
        if (videoVersions.length() == 0) return null

        var bestUrl: String? = null
        var bestWidth = 0
        var bestHeight = 0
        for (i in 0 until videoVersions.length()) {
            val v = videoVersions.optJSONObject(i) ?: continue
            val vUrl = v.optString("url", "")
            if (vUrl.isBlank()) continue
            val w = v.optInt("width", 0)
            val h = v.optInt("height", 0)
            if (bestUrl == null || (h in 1..1920 && h > bestHeight)) {
                bestUrl = vUrl
                bestWidth = w
                bestHeight = h
            }
        }
        val finalVideoUrl = bestUrl ?: return null
        directVideoCache[originalUrl] = finalVideoUrl

        val thumbnailUrl = item.optJSONObject("image_versions2")
            ?.optJSONArray("candidates")
            ?.optJSONObject(0)
            ?.optString("url", "")
            ?: ""

        val uploader = item.optJSONObject("user")?.optString("username", "")
            ?.ifBlank { null } ?: "Instagram Creator"
        val title = item.optJSONObject("caption")?.optString("text", "")
            ?.replace(Regex("\\s+"), " ")
            ?.trim()
            ?.take(90)
            ?.ifBlank { null } ?: "Instagram Reel ($shortcode)"
        val duration = item.optDouble("video_duration", 0.0).toInt()

        return mapOf(
            "id" to shortcode,
            "platform" to "Instagram",
            "title" to title,
            "uploader" to uploader,
            "durationSeconds" to duration,
            "thumbnailUrl" to thumbnailUrl,
            "width" to bestWidth,
            "height" to bestHeight,
            "sourceUrl" to originalUrl
        )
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

    private fun resolveRedirects(rawUrl: String, cookieHeader: String? = null): String {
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
                    if (!cookieHeader.isNullOrBlank()) {
                        setRequestProperty("Cookie", cookieHeader)
                    }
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

    private fun friendlyErrorMessage(e: Throwable): String {
        val raw = e.message ?: e.javaClass.simpleName
        return when {
            raw.contains("403", ignoreCase = true) && raw.contains("github", ignoreCase = true) ->
                "GitHub API rate limit reached on this network. Try again on mobile data or later."
            raw.contains("rate-limit", ignoreCase = true) ||
                raw.contains("login", ignoreCase = true) ||
                raw.contains("private", ignoreCase = true) ->
                "Instagram requires sign-in for this Reel. Open Settings (top-right) -> Sign in to Instagram, then try again."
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
