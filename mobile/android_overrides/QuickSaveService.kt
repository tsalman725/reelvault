package com.reelvault.reelvault

import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import org.json.JSONException
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.SocketTimeoutException
import java.net.URL
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

/** Saves links shared from other apps, one at a time, without starting Flutter. */
class QuickSaveService : Service() {
    enum class Phase { WORKING, SAVED, ALREADY_SAVED, NEEDS_PC, FAILED, STOPPED }

    /** [percent] is negative while there is no progress to show. */
    data class State(
        val phase: Phase,
        val title: String,
        val detail: String = "",
        val percent: Int = -1,
        val clipId: String? = null
    )

    private class Job(val id: Int, val link: String) {
        @Volatile var cancelled = false
        @Volatile var connection: HttpURLConnection? = null
    }

    private class StoppedException : Exception()
    private class SaveException(message: String) : Exception(message)

    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val jobs = ConcurrentHashMap<Int, Job>()
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val jobId = intent?.getIntExtra(EXTRA_JOB, 0) ?: 0
        val link = intent?.getStringExtra(EXTRA_LINK)
        when {
            intent?.action == ACTION_CANCEL -> cancel(jobId)
            link != null -> {
                val job = Job(jobId, link)
                jobs[jobId] = job
                showProgress(job, "ReelVault", "Getting the video...", -1)
                executor.execute { run(job) }
            }
        }
        if (jobs.isEmpty()) stopSelf()
        return START_NOT_STICKY
    }

    /** Android 15+ limits how long this kind of service may run. */
    override fun onTimeout(startId: Int, fgsType: Int) {
        jobs.keys.forEach { cancel(it) }
        stopSelf()
    }

    override fun onDestroy() {
        jobs.keys.forEach { cancel(it) }
        executor.shutdown()
        wakeLock?.let { if (it.isHeld) it.release() }
        super.onDestroy()
    }

    private fun cancel(jobId: Int) {
        val job = jobs[jobId] ?: return
        job.cancelled = true
        // Closing the connection wakes up a thread that is waiting for the server.
        job.connection?.let { connection -> Thread { connection.disconnect() }.start() }
    }

    private fun run(job: Job) {
        val result = try {
            save(job)
        } catch (e: StoppedException) {
            State(Phase.STOPPED, "Stopped")
        } catch (e: Exception) {
            if (job.cancelled) State(Phase.STOPPED, "Stopped") else failure(e)
        }
        mainHandler.post {
            jobs.remove(job.id)
            finish(job, result)
            if (jobs.isEmpty()) stopSelf()
        }
    }

    private fun failure(e: Exception) = State(
        Phase.FAILED,
        "Couldn't save it",
        when (e) {
            is SaveException -> e.message.orEmpty()
            is SocketTimeoutException -> "The server took too long to answer. Please try again."
            is IOException -> "Could not reach the server. Check your internet connection."
            else -> "Something went wrong. Try saving it in the app."
        }
    )

    private fun save(job: Job): State {
        val config = QuickSaveStore.config(this)
        if (config == null || config.serverUrl.isBlank()) {
            throw SaveException("Open ReelVault once to finish setting it up.")
        }
        val server = if (QuickSaveStore.isYoutube(job.link)) {
            if (!isReachable(config.pcUrl)) {
                return State(
                    Phase.NEEDS_PC,
                    "Can't find your PC",
                    "YouTube needs it. Start the server on it, then open ReelVault."
                )
            }
            config.pcUrl
        } else {
            config.serverUrl
        }

        report(job, State(Phase.WORKING, "Getting the video..."))
        val info = readJson(post(job, "$server/api/v1/extract", JSONObject().put("url", job.link), 90_000))
        val title = info.optString("title").ifBlank { "Untitled clip" }
        val sourceUrl = info.optString("sourceUrl").ifBlank { job.link }
        QuickSaveStore.findSaved(this, sourceUrl, config.isAudio)?.let {
            return State(Phase.ALREADY_SAVED, "You already have this", title, clipId = it)
        }

        val extension = if (config.isAudio) "mp3" else "mp4"
        val file = File(cacheDir, "quick_save_${job.id}.$extension")
        try {
            download(job, server, sourceUrl, config, title, file)
            report(job, State(Phase.WORKING, "Saving...", title, 100))
            val now = System.currentTimeMillis()
            val mediaUri = MediaFiles.save(this, file, "ReelVault_$now.$extension", config.isAudio)
            val durationMs = runCatching {
                MediaFiles.describe(this, Uri.parse(mediaUri), null)
            }.getOrDefault(0L)
            val clipId = "${now}_${info.optString("id")}"
            // The same shape as DownloadHistoryItem.toJson in Dart.
            QuickSaveStore.addRecord(
                this,
                JSONObject()
                    .put("id", clipId)
                    .put("title", title)
                    .put("uploader", info.optString("uploader"))
                    .put("platform", info.optString("platform"))
                    .put("qualityLabel", config.qualityLabel)
                    .put("isAudio", config.isAudio)
                    .put("mediaUri", mediaUri)
                    .put("thumbnailUrl", info.optString("thumbnailUrl"))
                    .put("downloadedAtMillis", now)
                    .put("sourceUrl", sourceUrl)
                    .put("durationSeconds", durationMs / 1000)
                    .put("collection", config.collection ?: JSONObject.NULL)
            )
            return State(Phase.SAVED, "Saved", title, 100, clipId)
        } finally {
            file.delete()
        }
    }

    private fun download(
        job: Job,
        server: String,
        sourceUrl: String,
        config: QuickSaveStore.Config,
        title: String,
        file: File
    ) {
        report(job, State(Phase.WORKING, "Preparing...", title))
        val body = JSONObject()
            .put("url", sourceUrl)
            .put("max_height", config.maxHeight)
            .put("audio_only", config.isAudio)
        val connection = post(job, "$server/api/v1/download", body, 5 * 60_000)
        val total = connection.contentLengthLong
        var received = 0L
        var lastPercent = -1
        connection.inputStream.use { input ->
            file.outputStream().use { output ->
                val buffer = ByteArray(64 * 1024)
                while (true) {
                    if (job.cancelled) throw StoppedException()
                    val count = input.read(buffer)
                    if (count < 0) break
                    output.write(buffer, 0, count)
                    received += count
                    val percent = if (total > 0) (received * 100 / total).toInt() else -1
                    if (percent != lastPercent) {
                        lastPercent = percent
                        report(job, State(Phase.WORKING, "Saving $percent%", title, percent))
                    }
                }
            }
        }
        if (received < 1024 || (total > 0 && received < total)) {
            throw SaveException("The download was cut off. Please try again.")
        }
    }

    private fun post(job: Job, url: String, body: JSONObject, timeoutMs: Int): HttpURLConnection {
        if (job.cancelled) throw StoppedException()
        val connection = URL(url).openConnection() as HttpURLConnection
        job.connection = connection
        connection.requestMethod = "POST"
        connection.connectTimeout = 60_000
        connection.readTimeout = timeoutMs
        connection.doOutput = true
        connection.setRequestProperty("Content-Type", "application/json")
        connection.outputStream.use { it.write(body.toString().toByteArray()) }
        if (connection.responseCode != HttpURLConnection.HTTP_OK) {
            val text = connection.errorStream?.bufferedReader()?.use { it.readText() }.orEmpty()
            val detail = try {
                JSONObject(text).opt("detail") as? String
            } catch (e: JSONException) {
                null
            }
            throw SaveException(detail ?: "The server had a problem (${connection.responseCode}).")
        }
        return connection
    }

    private fun readJson(connection: HttpURLConnection): JSONObject = try {
        JSONObject(connection.inputStream.bufferedReader().use { it.readText() })
    } catch (e: JSONException) {
        throw SaveException("The server sent an answer ReelVault could not read.")
    }

    private fun isReachable(baseUrl: String): Boolean {
        if (baseUrl.isBlank()) return false
        return try {
            val connection = URL("$baseUrl/health").openConnection() as HttpURLConnection
            connection.connectTimeout = 4_000
            connection.readTimeout = 4_000
            connection.responseCode == HttpURLConnection.HTTP_OK
        } catch (e: IOException) {
            false
        }
    }

    private fun report(job: Job, state: State) = mainHandler.post {
        if (jobs.containsKey(job.id) && !job.cancelled) {
            publish(job.id, state)
            val title = state.detail.ifBlank { "ReelVault" }
            showProgress(job, title, state.title, state.percent)
        }
    }

    private fun showProgress(job: Job, title: String, text: String, percent: Int) {
        val cancelIntent = PendingIntent.getService(
            this,
            job.id,
            Intent(this, QuickSaveService::class.java)
                .setAction(ACTION_CANCEL)
                .putExtra(EXTRA_JOB, job.id),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val notification =
            DownloadSupport.progressNotification(this, title, text, percent, cancelIntent)
        try {
            DownloadSupport.startForeground(this, NOTIFICATION_ID, notification)
            if (wakeLock == null) wakeLock = DownloadSupport.acquireWakeLock(this)
        } catch (e: RuntimeException) {
            // Android can refuse a foreground service. The download carries on without it.
        }
    }

    /** Tells the card, or leaves a notification if the card has been closed. */
    private fun finish(job: Job, state: State) {
        val cardIsOpen = publish(job.id, state)
        if (cardIsOpen || state.phase == Phase.STOPPED) return
        val tap = if (state.clipId != null) {
            MainActivity.openClip(this, state.clipId)
        } else {
            MainActivity.openLink(this, job.link)
        }
        val tapIntent = PendingIntent.getActivity(
            this,
            job.id,
            tap,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        DownloadSupport.notifications(this).notify(
            RESULT_NOTIFICATION_BASE + job.id,
            DownloadSupport.resultNotification(this, state.title, state.detail, tapIntent)
        )
    }

    companion object {
        private const val NOTIFICATION_ID = 1002
        private const val RESULT_NOTIFICATION_BASE = 2000
        private const val ACTION_CANCEL = "com.reelvault.action.CANCEL_QUICK_SAVE"
        private const val EXTRA_JOB = "job"
        private const val EXTRA_LINK = "link"

        // Only touched on the main thread.
        private var lastJobId = 0
        private val listeners = mutableMapOf<Int, (State) -> Unit>()

        /** Starts saving [link] and returns an id for [listen] and [cancel]. */
        fun start(context: Context, link: String): Int {
            val id = ++lastJobId
            context.startService(
                Intent(context, QuickSaveService::class.java)
                    .putExtra(EXTRA_JOB, id)
                    .putExtra(EXTRA_LINK, link)
            )
            return id
        }

        fun cancel(context: Context, jobId: Int) {
            context.startService(
                Intent(context, QuickSaveService::class.java)
                    .setAction(ACTION_CANCEL)
                    .putExtra(EXTRA_JOB, jobId)
            )
        }

        fun listen(jobId: Int, listener: ((State) -> Unit)?) {
            if (listener == null) listeners.remove(jobId) else listeners[jobId] = listener
        }

        private fun publish(jobId: Int, state: State): Boolean {
            val listener = listeners[jobId] ?: return false
            listener(state)
            return true
        }
    }
}
