package com.reelvault.reelvault

import android.content.ContentValues
import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import java.io.File
import java.io.FileInputStream

/** Saves clips to the Gallery or Music, and reads details back from saved clips. */
object MediaFiles {
    private const val COVER_WIDTH = 360
    private const val COVER_HEIGHT = 640

    fun save(context: Context, sourceFile: File, displayName: String, isAudio: Boolean): String {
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
            val resolver = context.contentResolver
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

    /**
     * Returns the clip's length in milliseconds, and writes a small cover picture to
     * [coverFile] unless it is null or already there. Throws if the clip is gone.
     */
    fun describe(context: Context, uri: Uri, coverFile: File?): Long {
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(context, uri)
            val durationMs = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLongOrNull() ?: 0L
            if (coverFile != null && !coverFile.exists()) {
                // Many clips open on a black frame, so look a little way in.
                val timeUs = minOf(1_000L, durationMs / 3) * 1_000L
                frameAt(retriever, timeUs)?.let { writeCover(it, coverFile) }
            }
            return durationMs
        } finally {
            retriever.release()
        }
    }

    private fun frameAt(retriever: MediaMetadataRetriever, timeUs: Long): Bitmap? {
        val option = MediaMetadataRetriever.OPTION_CLOSEST_SYNC
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            retriever.getScaledFrameAtTime(timeUs, option, COVER_WIDTH, COVER_HEIGHT)
        } else {
            retriever.getFrameAtTime(timeUs, option)
        }
    }

    private fun writeCover(frame: Bitmap, coverFile: File) {
        coverFile.parentFile?.mkdirs()
        // Rename at the end, so that a half-written cover is never shown.
        val partial = File(coverFile.path + ".part")
        partial.outputStream().use { frame.compress(Bitmap.CompressFormat.JPEG, 82, it) }
        partial.renameTo(coverFile)
        frame.recycle()
    }
}
