package com.seita.seitify

import android.content.Context
import android.webkit.CookieManager
import com.yausername.youtubedl_android.YoutubeDLRequest
import java.io.File
import java.net.URI

/**
 * What a site expects to see before it hands over a video: the login cookies and browser that
 * opened the page. Pages found in Seitify's browser carry these, so yt-dlp can reach videos that
 * need a login, and media links that only work for the page that embedded them.
 */
data class SiteAccess(
    val cookies: String = "",
    val referer: String = "",
    val userAgent: String = "",
) {
    fun applyTo(request: YoutubeDLRequest): YoutubeDLRequest = request.apply {
        if (File(cookies).isFile) addOption("--cookies", cookies)
        if (referer.isNotEmpty()) addOption("--referer", referer)
        if (userAgent.isNotEmpty()) addOption("--user-agent", userAgent)
    }

    fun toMap() = mapOf("cookies" to cookies, "referer" to referer, "userAgent" to userAgent)

    companion object {
        private const val COOKIE_DIR = "cookies"

        fun from(map: Map<*, *>?) = SiteAccess(
            cookies = map?.get("cookies") as? String ?: "",
            referer = map?.get("referer") as? String ?: "",
            userAgent = map?.get("userAgent") as? String ?: "",
        )

        /**
         * Writes the browser's cookies for these addresses in the Netscape format yt-dlp reads.
         * Only these hosts are written, not the whole cookie jar.
         */
        fun cookieFile(context: Context, urls: List<String>): String {
            val manager = CookieManager.getInstance()
            val lines = mutableListOf("# Netscape HTTP Cookie File")
            for (url in urls.distinct()) {
                val host = runCatching { URI(url).host }.getOrNull() ?: continue
                val cookies = manager.getCookie(url) ?: continue
                for (pair in cookies.split(";")) {
                    val name = pair.substringBefore("=").trim()
                    if (name.isEmpty()) continue
                    val value = pair.substringAfter("=", "").trim()
                    lines += listOf(".$host", "TRUE", "/", "TRUE", "0", name, value).joinToString("\t")
                }
            }
            if (lines.size == 1) return ""
            val dir = File(context.cacheDir, COOKIE_DIR).apply { mkdirs() }
            return File(dir, "${urls.first().hashCode()}.txt").apply {
                writeText(lines.joinToString("\n", postfix = "\n"))
            }.absolutePath
        }
    }
}
