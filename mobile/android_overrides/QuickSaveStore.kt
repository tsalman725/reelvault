package com.reelvault.reelvault

import android.content.Context
import android.content.SharedPreferences
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import java.net.URI

/**
 * Hands information between the app and [QuickSaveService], which saves shared links
 * without starting Flutter. The app writes the settings here and collects finished
 * clips the next time it opens.
 */
object QuickSaveStore {
    private const val PREFS = "reelvault_quick_save"
    private const val KEY_CONFIG = "config"
    private const val KEY_RECORDS = "records"

    // Where the app's Dart code keeps the library. See download_history_service.dart.
    private const val FLUTTER_PREFS = "FlutterSharedPreferences"
    private const val FLUTTER_HISTORY_KEY = "flutter.reelvault_download_history_v1"

    private val LINK = Regex("https?://\\S+", RegexOption.IGNORE_CASE)
    private val YOUTUBE_HOSTS = listOf("youtube.com", "youtu.be")
    private val SUPPORTED_HOSTS = YOUTUBE_HOSTS + listOf(
        "facebook.com", "fb.watch", "fb.com", "instagram.com", "instagr.am", "x.com", "twitter.com"
    )

    data class Config(
        val enabled: Boolean,
        val serverUrl: String,
        val pcUrl: String,
        val maxHeight: Int,
        val isAudio: Boolean,
        val qualityLabel: String,
        val collection: String?
    )

    /** Null until the app has been opened once. */
    fun config(context: Context): Config? {
        val raw = prefs(context).getString(KEY_CONFIG, null) ?: return null
        return try {
            val json = JSONObject(raw)
            Config(
                enabled = json.optBoolean("enabled", true),
                serverUrl = json.optString("serverUrl"),
                pcUrl = json.optString("pcUrl"),
                maxHeight = json.optInt("maxHeight", 1080),
                isAudio = json.optBoolean("isAudio"),
                qualityLabel = json.optString("qualityLabel"),
                collection = json.optString("collection").ifBlank { null }
            )
        } catch (e: JSONException) {
            null
        }
    }

    fun saveConfig(context: Context, config: Map<*, *>) {
        prefs(context).edit().putString(KEY_CONFIG, JSONObject(config).toString()).apply()
    }

    @Synchronized
    fun addRecord(context: Context, record: JSONObject) {
        val records = JSONArray(records(context)).put(record)
        // commit, not apply: the process may end as soon as the service stops.
        prefs(context).edit().putString(KEY_RECORDS, records.toString()).commit()
    }

    /** Finished clips the app has not collected yet, as a JSON array. */
    @Synchronized
    fun records(context: Context): String = prefs(context).getString(KEY_RECORDS, null) ?: "[]"

    @Synchronized
    fun removeRecords(context: Context, ids: Collection<String>) {
        val all = JSONArray(records(context))
        val kept = JSONArray()
        for (i in 0 until all.length()) {
            val record = all.getJSONObject(i)
            if (record.optString("id") !in ids) kept.put(record)
        }
        prefs(context).edit().putString(KEY_RECORDS, kept.toString()).apply()
    }

    /** The id of a clip already saved from [sourceUrl] in the same form, or null. */
    fun findSaved(context: Context, sourceUrl: String, isAudio: Boolean): String? {
        val history = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
            .getString(FLUTTER_HISTORY_KEY, null) ?: "[]"
        for (raw in listOf(records(context), history)) {
            try {
                val items = JSONArray(raw)
                for (i in 0 until items.length()) {
                    val item = items.getJSONObject(i)
                    if (item.optString("sourceUrl") == sourceUrl &&
                        item.optBoolean("isAudio") == isAudio
                    ) {
                        return item.optString("id")
                    }
                }
            } catch (e: JSONException) {
                continue
            }
        }
        return null
    }

    fun findLink(text: String?): String? =
        LINK.findAll(text.orEmpty())
            .map { it.value.trimEnd(')', ',', '.', ';', '!', '?') }
            .firstOrNull { hostMatches(it, SUPPORTED_HOSTS) }

    fun isYoutube(link: String): Boolean = hostMatches(link, YOUTUBE_HOSTS)

    private fun hostMatches(link: String, domains: List<String>): Boolean {
        val host = try {
            URI(link).host?.lowercase()
        } catch (e: java.net.URISyntaxException) {
            null
        } ?: return false
        return domains.any { host == it || host.endsWith(".$it") }
    }

    private fun prefs(context: Context): SharedPreferences =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
}
