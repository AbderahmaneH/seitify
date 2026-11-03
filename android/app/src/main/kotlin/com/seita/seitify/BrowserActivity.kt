package com.seita.seitify

import android.annotation.SuppressLint
import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.inputmethod.EditorInfo
import android.webkit.CookieManager
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.EditText
import android.widget.ImageButton
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import org.json.JSONArray

/**
 * A small browser that notices the videos a page plays. Sites yt-dlp cannot read still have to
 * fetch their video somewhere, and that request is what gets caught here. Logging in here also
 * lets yt-dlp use that login, for sites that hide videos from visitors.
 */
class BrowserActivity : Activity() {
    private val main = Handler(Looper.getMainLooper())
    private val found = linkedMapOf<String, String>()
    private lateinit var web: WebView
    private lateinit var address: EditText
    private lateinit var status: TextView
    private lateinit var foundButton: Button
    private lateinit var loading: ProgressBar

    private var pageColor = 0
    private var barColor = 0
    private var textColor = 0
    private var mutedColor = 0
    private var accentColor = 0
    private var onAccentColor = 0

    private val scan = object : Runnable {
        override fun run() {
            web.evaluateJavascript(SCAN_SCRIPT) { result ->
                runCatching {
                    val list = JSONArray(result)
                    for (i in 0 until list.length()) add(list.getString(i))
                }
            }
            main.postDelayed(this, SCAN_EVERY_MS)
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        pageColor = intent.getIntExtra("background", Color.parseColor("#0F1416"))
        barColor = intent.getIntExtra("surface", Color.parseColor("#171E21"))
        textColor = intent.getIntExtra("text", Color.parseColor("#ECEEEA"))
        mutedColor = intent.getIntExtra("muted", Color.parseColor("#9FABAC"))
        accentColor = intent.getIntExtra("accent", Color.parseColor("#F2B27E"))
        onAccentColor = intent.getIntExtra("onAccent", Color.parseColor("#2B1A0C"))
        window.statusBarColor = barColor
        window.navigationBarColor = barColor

        web = WebView(this).apply {
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.loadWithOverviewMode = true
            settings.useWideViewPort = true
            settings.allowFileAccess = false
            webViewClient = Client()
            webChromeClient = object : WebChromeClient() {
                override fun onProgressChanged(view: WebView, progress: Int) {
                    loading.progress = progress
                    loading.visibility = if (progress < 100) View.VISIBLE else View.INVISIBLE
                }
            }
        }
        CookieManager.getInstance().setAcceptThirdPartyCookies(web, true)

        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(pageColor)
            fitsSystemWindows = true
            addView(topBar())
            loading = ProgressBar(context, null, android.R.attr.progressBarStyleHorizontal).apply {
                max = 100
                progressTintList = android.content.res.ColorStateList.valueOf(accentColor)
            }
            addView(loading, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(3)))
            addView(web, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
            addView(bottomBar())
        })
        open(intent.getStringExtra("url").orEmpty().ifEmpty { HOME })
        main.postDelayed(scan, SCAN_EVERY_MS)
    }

    private fun dp(value: Int) =
        TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, value.toFloat(), resources.displayMetrics).toInt()

    private fun rounded(color: Int, radius: Int) = GradientDrawable().apply {
        setColor(color)
        cornerRadius = dp(radius).toFloat()
    }

    private fun topBar() = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        setBackgroundColor(barColor)
        setPadding(dp(4), dp(8), dp(12), dp(8))
        addView(ImageButton(context).apply {
            setImageResource(R.drawable.ic_widget_close)
            setColorFilter(textColor)
            background = null
            contentDescription = "Close"
            setOnClickListener { finish() }
        }, LinearLayout.LayoutParams(dp(48), dp(48)))
        address = EditText(context).apply {
            setSingleLine()
            textSize = 15f
            setTextColor(textColor)
            setHintTextColor(mutedColor)
            hint = "Search or type a web address"
            imeOptions = EditorInfo.IME_ACTION_GO
            // As in any browser, tapping the address selects it so typing replaces it.
            setSelectAllOnFocus(true)
            inputType = android.text.InputType.TYPE_TEXT_VARIATION_URI
            background = rounded(pageColor, 12)
            setPadding(dp(14), dp(10), dp(14), dp(10))
            setOnEditorActionListener { _, action, _ ->
                if (action == EditorInfo.IME_ACTION_GO) {
                    open(text.toString().trim())
                    true
                } else {
                    false
                }
            }
        }
        addView(address, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
    }

    private fun bottomBar() = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        gravity = Gravity.CENTER_VERTICAL
        setBackgroundColor(barColor)
        setPadding(dp(16), dp(10), dp(12), dp(10))
        status = TextView(context).apply {
            textSize = 13f
            setTextColor(mutedColor)
            maxLines = 2
            ellipsize = TextUtils.TruncateAt.END
            text = "Play the video on the page and Seitify will find it."
        }
        addView(status, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        addView(button("Use page", barColor, textColor) { finishWith(web.url.orEmpty()) })
        foundButton = button("", accentColor, onAccentColor) { choose() }.apply { visibility = View.GONE }
        addView(foundButton)
    }

    private fun button(label: String, color: Int, labelColor: Int, onClick: () -> Unit) = Button(this).apply {
        text = label
        isAllCaps = false
        textSize = 14f
        typeface = Typeface.DEFAULT_BOLD
        setTextColor(labelColor)
        background = rounded(color, 12)
        stateListAnimator = null
        minHeight = dp(42)
        setPadding(dp(14), 0, dp(14), 0)
        setOnClickListener { onClick() }
        layoutParams = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.WRAP_CONTENT, dp(42),
        ).apply { marginStart = dp(8) }
    }

    private fun open(input: String) {
        if (input.isEmpty()) return
        val url = when {
            input.startsWith("http://") || input.startsWith("https://") -> input
            input.contains('.') && !input.contains(' ') -> "https://$input"
            else -> "https://duckduckgo.com/?q=" + java.net.URLEncoder.encode(input, "UTF-8")
        }
        web.loadUrl(url)
    }

    /** Called from the WebView's network thread for every request the page makes. */
    private fun add(url: String) {
        if (!url.startsWith("http") || IGNORED.any { it in url }) return
        val path = url.substringBefore('?').substringBefore('#').lowercase()
        val kind = MEDIA.entries.firstOrNull { path.endsWith(".${it.key}") }?.value ?: return
        main.post {
            if (found.containsKey(url)) return@post
            found[url] = kind
            val count = found.size
            foundButton.text = if (count == 1) "1 video found" else "$count found"
            foundButton.visibility = View.VISIBLE
            status.text = "Tap to save what was found, or use the whole page."
        }
    }

    private fun choose() {
        val items = found.entries.toList().asReversed()
        if (items.size == 1) {
            finishWith(items.first().key)
            return
        }
        val labels = items.map { (url, kind) ->
            "$kind  ·  ${url.substringBefore('?').substringAfterLast('/').take(48)}"
        }.toTypedArray()
        AlertDialog.Builder(this)
            .setTitle("Found on this page")
            .setItems(labels) { _, i -> finishWith(items[i].key) }
            .show()
    }

    private fun finishWith(url: String) {
        if (url.isEmpty()) return
        val page = web.url.orEmpty()
        CookieManager.getInstance().flush()
        val result = Intent()
            .putExtra("url", url)
            .putExtra("page", page)
            .putExtra("title", web.title.orEmpty())
            .putExtra("cookies", SiteAccess.cookieFile(this, listOf(page, url)))
            .putExtra("referer", if (url == page) "" else page)
            .putExtra("userAgent", web.settings.userAgentString)
        setResult(RESULT_OK, result)
        finish()
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        if (keyCode == KeyEvent.KEYCODE_BACK && web.canGoBack()) {
            web.goBack()
            return true
        }
        return super.onKeyDown(keyCode, event)
    }

    override fun onDestroy() {
        main.removeCallbacks(scan)
        web.destroy()
        super.onDestroy()
    }

    private inner class Client : WebViewClient() {
        override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? {
            add(request.url.toString())
            return null
        }

        override fun onPageStarted(view: WebView, url: String, favicon: android.graphics.Bitmap?) {
            address.setText(url)
        }

        override fun onPageFinished(view: WebView, url: String) {
            address.setText(url)
        }
    }

    private companion object {
        const val HOME = "https://duckduckgo.com"
        const val SCAN_EVERY_MS = 2500L

        /** Players set their source in script, so the page itself is asked as well. */
        const val SCAN_SCRIPT = "(function(){return Array.from(document.querySelectorAll(" +
            "'video,video source,audio,audio source')).map(function(e){return e.currentSrc||e.src})" +
            ".filter(function(u){return u&&u.indexOf('http')===0});})()"

        val MEDIA = linkedMapOf(
            "m3u8" to "Stream", "mpd" to "Stream", "mp4" to "MP4", "m4v" to "MP4", "webm" to "WEBM",
            "mkv" to "MKV", "mov" to "MOV", "mp3" to "MP3", "m4a" to "M4A", "aac" to "AAC",
            "ogg" to "OGG", "opus" to "OPUS", "flac" to "FLAC", "wav" to "WAV",
        )

        /** YouTube is read far better by yt-dlp, and ad networks are not what anyone came for. */
        val IGNORED = listOf("googlevideo.com", "doubleclick", "googlesyndication", "/ads/", "adservice")
    }
}
