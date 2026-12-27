package com.reelvault.reelvault

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.ClipDrawable
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.LayerDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView

/**
 * A small card over the app the user shared from. It saves the link straight away, and
 * saving carries on if the card is closed. Without a usable link, or if the user turned
 * this off, the link opens in the full app instead.
 */
class ShareActivity : Activity() {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val progress = ClipDrawable(
        ColorDrawable(Color.parseColor("#5B2FE0")), Gravity.START, ClipDrawable.HORIZONTAL
    )
    private lateinit var titleView: TextView
    private lateinit var detailView: TextView
    private lateinit var button: Button
    private var jobId = 0

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val text = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
        val link = QuickSaveStore.findLink(text)
        if (link == null || QuickSaveStore.config(this)?.enabled != true) {
            startActivity(MainActivity.openLink(this, text.orEmpty()))
            finish()
            return
        }

        setContentView(createCard())
        window.setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
        window.setGravity(Gravity.BOTTOM)
        jobId = QuickSaveService.start(this, link)
        QuickSaveService.listen(jobId) { show(it, link) }
        show(QuickSaveService.State(QuickSaveService.Phase.WORKING, "Getting the video..."), link)
    }

    override fun onDestroy() {
        QuickSaveService.listen(jobId, null)
        mainHandler.removeCallbacksAndMessages(null)
        super.onDestroy()
    }

    private fun show(state: QuickSaveService.State, link: String) {
        titleView.text = state.title
        detailView.text = state.detail
        detailView.visibility = if (state.detail.isBlank()) View.GONE else View.VISIBLE
        // ClipDrawable levels run from 0 to 10000.
        progress.level = state.percent.coerceIn(0, 100) * 100

        when (state.phase) {
            QuickSaveService.Phase.WORKING -> setButton("Cancel") {
                QuickSaveService.cancel(this, jobId)
                finish()
            }
            QuickSaveService.Phase.SAVED, QuickSaveService.Phase.ALREADY_SAVED -> {
                val clipId = state.clipId.orEmpty()
                setButton("Watch") { openApp(MainActivity.openClip(this, clipId)) }
                mainHandler.postDelayed({ finish() }, CLOSE_DELAY_MS)
            }
            QuickSaveService.Phase.NEEDS_PC, QuickSaveService.Phase.FAILED ->
                setButton("Open app") { openApp(MainActivity.openLink(this, link)) }
            QuickSaveService.Phase.STOPPED -> finish()
        }
    }

    private fun setButton(label: String, action: () -> Unit) {
        button.text = label
        button.setOnClickListener { action() }
    }

    private fun openApp(intent: Intent) {
        startActivity(intent)
        finish()
    }

    private fun createCard(): View {
        val bold = appFont("Archivo-Bold")
        titleView = TextView(this).apply {
            textSize = 20f
            typeface = bold
            setTextColor(Color.WHITE)
            accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        }
        detailView = TextView(this).apply {
            textSize = 14f
            typeface = appFont("Archivo-Medium")
            setTextColor(Color.WHITE)
            maxLines = 3
            ellipsize = TextUtils.TruncateAt.END
        }
        button = Button(this).apply {
            textSize = 16f
            typeface = bold
            isAllCaps = false
            stateListAnimator = null
            setTextColor(INK)
            background = rounded(Color.WHITE, 12)
            minWidth = dp(92)
            setPadding(dp(16), 0, dp(16), 0)
        }
        val texts = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(titleView)
            addView(detailView)
        }
        val card = LinearLayout(this).apply {
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(18), dp(16), dp(16), dp(16))
            background = LayerDrawable(arrayOf(rounded(INK, 20), progress))
            // The outline comes from the rounded layer, so the progress is cut to it.
            outlineProvider = object : android.view.ViewOutlineProvider() {
                override fun getOutline(view: View, outline: android.graphics.Outline) {
                    outline.setRoundRect(0, 0, view.width, view.height, dp(20).toFloat())
                }
            }
            clipToOutline = true
            addView(texts, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
            addView(
                button,
                LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, dp(52)).apply {
                    marginStart = dp(14)
                }
            )
        }
        return FrameLayout(this).apply {
            setPadding(dp(12), 0, dp(12), dp(16))
            addView(card)
        }
    }

    private fun appFont(name: String): Typeface = try {
        Typeface.createFromAsset(assets, "flutter_assets/assets/fonts/$name.ttf")
    } catch (e: RuntimeException) {
        Typeface.DEFAULT_BOLD
    }

    private fun rounded(color: Int, radius: Int) = GradientDrawable().apply {
        setColor(color)
        cornerRadius = dp(radius).toFloat()
    }

    private fun Context.dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()

    private companion object {
        val INK = Color.parseColor("#12202B")
        const val CLOSE_DELAY_MS = 5_000L
    }
}
