package com.reelvault.reelvault

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.view.Surface
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.io.IOException

/**
 * Plays one clip at a time with Android's own player, drawing video into a Flutter
 * texture. This avoids adding a player library to the app.
 */
class PlayerBridge(
    private val context: Context,
    private val textures: TextureRegistry,
    messenger: BinaryMessenger,
    private val keepScreenOn: (Boolean) -> Unit
) : MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, "com.reelvault/player")
    private val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val audioAttributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE)
        .build()

    private var session = 0
    private var player: MediaPlayer? = null
    private var texture: TextureRegistry.SurfaceTextureEntry? = null
    private var surface: Surface? = null
    private var focusRequest: AudioFocusRequest? = null

    private val focusListener = AudioManager.OnAudioFocusChangeListener { change ->
        if (change < 0) {
            pause()
            channel.invokeMethod("onPaused", null)
        }
    }

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "open" -> {
                session = call.argument<Int>("session") ?: 0
                open(Uri.parse(call.argument<String>("uri").orEmpty()), result)
            }
            "play" -> {
                play()
                result.success(null)
            }
            "pause" -> {
                pause()
                result.success(null)
            }
            "seek" -> {
                seek(call.argument<Int>("positionMs") ?: 0)
                result.success(null)
            }
            "position" -> result.success(player?.currentPosition ?: 0)
            "close" -> {
                // A newer screen may have opened another clip already.
                if (call.argument<Int>("session") == session) release()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun open(uri: Uri, result: MethodChannel.Result) {
        release()
        val next = MediaPlayer()
        player = next
        var replied = false

        next.setAudioAttributes(audioAttributes)
        next.setOnPreparedListener {
            // The user may have moved on to another clip while this one was loading.
            if (player !== next) return@setOnPreparedListener
            replied = true
            result.success(
                mapOf(
                    "textureId" to attachVideo(next),
                    "width" to next.videoWidth,
                    "height" to next.videoHeight,
                    "durationMs" to next.duration.coerceAtLeast(0),
                    "hasSound" to hasSound(next)
                )
            )
        }
        next.setOnCompletionListener {
            keepScreenOn(false)
            channel.invokeMethod("onCompleted", null)
        }
        next.setOnInfoListener { _, what, _ ->
            if (player === next && what == MEDIA_INFO_AUDIO_NOT_PLAYING) {
                channel.invokeMethod("onSoundFailed", null)
            }
            false
        }
        next.setOnErrorListener { _, _, _ ->
            if (player === next) {
                release()
                if (replied) {
                    channel.invokeMethod("onError", null)
                } else {
                    replied = true
                    result.error("PLAY_FAILED", "This clip can't be played.", null)
                }
            }
            true
        }

        try {
            next.setDataSource(context, uri)
            next.prepareAsync()
        } catch (e: IOException) {
            failOpen(result, e)
        } catch (e: RuntimeException) {
            failOpen(result, e)
        }
    }

    private fun failOpen(result: MethodChannel.Result, e: Exception) {
        release()
        result.error("PLAY_FAILED", e.message, null)
    }

    /** Returns the texture showing the video, or null for sound-only clips. */
    private fun attachVideo(target: MediaPlayer): Long? {
        if (target.videoWidth <= 0 || target.videoHeight <= 0) return null
        // Do not use Flutter's newer SurfaceProducer here. On a real phone it showed some
        // clips as slanted stripes, though they played fine in the Gallery. A
        // SurfaceTexture leaves the decoder's memory layout and cropping to Android.
        val nextTexture = textures.createSurfaceTexture()
        nextTexture.surfaceTexture()
            .setDefaultBufferSize(target.videoWidth, target.videoHeight)
        val nextSurface = Surface(nextTexture.surfaceTexture())
        target.setSurface(nextSurface)
        texture = nextTexture
        surface = nextSurface
        return nextTexture.id()
    }

    private fun hasSound(target: MediaPlayer): Boolean = try {
        target.trackInfo.any { it.trackType == MediaPlayer.TrackInfo.MEDIA_TRACK_TYPE_AUDIO }
    } catch (e: RuntimeException) {
        // Some phones cannot list tracks. Say nothing rather than something wrong.
        true
    }

    private fun play() {
        val target = player ?: return
        if (!requestFocus()) return
        target.start()
        keepScreenOn(target.videoWidth > 0)
    }

    private fun pause() {
        player?.let { if (it.isPlaying) it.pause() }
        keepScreenOn(false)
    }

    private fun seek(positionMs: Int) {
        val target = player ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            target.seekTo(positionMs.toLong(), MediaPlayer.SEEK_CLOSEST)
        } else {
            target.seekTo(positionMs)
        }
    }

    private fun requestFocus(): Boolean {
        val granted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val request = focusRequest
                ?: AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                    .setAudioAttributes(audioAttributes)
                    .setOnAudioFocusChangeListener(focusListener)
                    .build()
                    .also { focusRequest = it }
            audioManager.requestAudioFocus(request)
        } else {
            @Suppress("DEPRECATION")
            audioManager.requestAudioFocus(
                focusListener, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN
            )
        }
        return granted == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
    }

    private fun abandonFocus() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            focusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
        } else {
            @Suppress("DEPRECATION")
            audioManager.abandonAudioFocus(focusListener)
        }
    }

    fun release() {
        player?.release()
        player = null
        surface?.release()
        surface = null
        texture?.release()
        texture = null
        abandonFocus()
        keepScreenOn(false)
    }

    fun dispose() {
        release()
        channel.setMethodCallHandler(null)
    }

    private companion object {
        /** MediaPlayer.MEDIA_INFO_AUDIO_NOT_PLAYING, which needs a newer Android to name. */
        const val MEDIA_INFO_AUDIO_NOT_PLAYING = 804
    }
}
