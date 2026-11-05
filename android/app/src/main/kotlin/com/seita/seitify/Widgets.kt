package com.seita.seitify

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.graphics.RectF
import android.os.Build
import android.os.Bundle
import android.util.SizeF
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.RemoteViews
import java.io.File
import kotlin.math.max

/** The song shown on the home screen, kept so a widget can be drawn while the app is closed. */
object WidgetState {
    private const val PREFS = "widget"
    private const val STRIP_PIXELS = 192
    private const val SQUARE_PIXELS = 360
    private const val PREVIEW_DIR = "widget-preview"

    /** Below this width the strip drops its previous button. */
    private const val NARROW_DP = 240f

    /** Below this height the strip uses its slim layout, which has no artist line. */
    private const val SHORT_DP = 64f

    /** The smallest a one-row widget can be: one cell is at least 40dp tall. */
    private const val MIN_DP = 40f

    const val ACTION_SEARCH = "com.seita.seitify.SEARCH"
    const val ACTION_LINK = "com.seita.seitify.SAVE_LINK"
    const val ACTION_LIKED = "com.seita.seitify.PLAY_LIKED"

    fun save(context: Context, state: Map<*, *>) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putString("title", state["title"] as? String ?: "")
            .putString("artist", state["artist"] as? String ?: "")
            .putString("art", state["art"] as? String ?: "")
            .putBoolean("playing", state["playing"] as? Boolean ?: false)
            .putInt("accent", (state["accent"] as? Number)?.toInt() ?: 0)
            .putInt("onAccent", (state["onAccent"] as? Number)?.toInt() ?: 0)
            .apply()
        refresh(context)
    }

    private fun ids(context: Context, manager: AppWidgetManager, provider: Class<*>) =
        manager.getAppWidgetIds(ComponentName(context, provider))

    fun refresh(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        val art = Art(context)
        for (id in ids(context, manager, NowPlayingWidget::class.java)) {
            manager.updateAppWidget(id, strip(context, art, manager.getAppWidgetOptions(id)))
        }
        for (id in ids(context, manager, CoverWidget::class.java)) {
            manager.updateAppWidget(id, square(context, art))
        }
        for (id in ids(context, manager, ShortcutsWidget::class.java)) {
            manager.updateAppWidget(id, shortcuts(context))
        }
    }

    /**
     * The cover, decoded once per refresh. Every size of a widget gets the same picture object,
     * which Android sends only once; separate copies could pass the 1 MB limit for a widget update
     * and leave a blank "Can't load widget".
     */
    private class Art(context: Context) {
        private val path = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString("art", "").orEmpty()
        val strip: Bitmap? by lazy { cover(path, STRIP_PIXELS, rounded = true) }
        val square: Bitmap? by lazy { cover(path, SQUARE_PIXELS, rounded = false) }
    }

    /** The 4×1 player. On Android 12 and up the launcher picks the layout that fits as it resizes. */
    private fun strip(context: Context, art: Art, options: Bundle?): RemoteViews {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            return RemoteViews(
                mapOf(
                    SizeF(MIN_DP, MIN_DP) to stripLayout(context, art, narrow = true, short = true),
                    SizeF(MIN_DP, SHORT_DP) to stripLayout(context, art, narrow = true, short = false),
                    SizeF(NARROW_DP, MIN_DP) to stripLayout(context, art, narrow = false, short = true),
                    SizeF(NARROW_DP, SHORT_DP) to stripLayout(context, art, narrow = false, short = false),
                )
            )
        }
        // Older Android gives the size in portrait as the narrowest width and tallest height.
        val width = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH) ?: 0
        val height = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT) ?: 0
        return stripLayout(
            context, art,
            narrow = width in 1 until NARROW_DP.toInt(),
            short = height in 1 until SHORT_DP.toInt(),
        )
    }

    private fun stripLayout(context: Context, art: Art, narrow: Boolean, short: Boolean): RemoteViews {
        val layout = if (short) R.layout.widget_now_playing_slim else R.layout.widget_now_playing
        val views = RemoteViews(context.packageName, layout)
        fillPlayer(context, views)
        val cover = art.strip
        if (cover != null) views.setImageViewBitmap(R.id.widget_cover, cover)
        else views.setImageViewResource(R.id.widget_cover, R.drawable.widget_cover_empty)
        if (narrow) views.setViewVisibility(R.id.widget_previous, View.GONE)
        return views
    }

    /** The 2×2 player: the cover fills the widget, with the controls over its lower part. */
    private fun square(context: Context, art: Art): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_cover)
        fillPlayer(context, views)
        val cover = art.square
        if (cover != null) {
            views.setImageViewBitmap(R.id.widget_cover, cover)
            views.setViewVisibility(R.id.widget_cover, View.VISIBLE)
            views.setViewVisibility(R.id.widget_empty_record, View.GONE)
        } else {
            views.setViewVisibility(R.id.widget_cover, View.GONE)
            views.setViewVisibility(R.id.widget_empty_record, View.VISIBLE)
        }
        return views
    }

    /** Text, play state, colours and buttons, which every player layout shares. */
    private fun fillPlayer(context: Context, views: RemoteViews) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val title = prefs.getString("title", "").orEmpty()
        views.setTextViewText(R.id.widget_title, title.ifEmpty { context.getString(R.string.widget_idle_title) })
        views.setTextViewText(
            R.id.widget_artist,
            prefs.getString("artist", "").orEmpty().ifEmpty { context.getString(R.string.widget_idle_detail) },
        )
        val playing = prefs.getBoolean("playing", false)
        views.setImageViewResource(
            R.id.widget_play_icon, if (playing) R.drawable.ic_widget_pause else R.drawable.ic_widget_play,
        )
        prefs.getInt("accent", 0).takeIf { it != 0 }?.let { views.setInt(R.id.widget_play_bg, "setColorFilter", it) }
        prefs.getInt("onAccent", 0).takeIf { it != 0 }?.let { views.setInt(R.id.widget_play_icon, "setColorFilter", it) }
        // The record only slides out while music plays, as it does in the app.
        views.setViewVisibility(R.id.widget_record, if (playing) View.VISIBLE else View.INVISIBLE)
        views.setOnClickPendingIntent(android.R.id.background, openApp(context, null, 0))
        views.setOnClickPendingIntent(R.id.widget_play, mediaKey(context, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE))
        views.setOnClickPendingIntent(R.id.widget_next, mediaKey(context, KeyEvent.KEYCODE_MEDIA_NEXT))
        views.setOnClickPendingIntent(R.id.widget_previous, mediaKey(context, KeyEvent.KEYCODE_MEDIA_PREVIOUS))
    }

    fun shortcuts(context: Context) = RemoteViews(context.packageName, R.layout.widget_shortcuts).apply {
        setOnClickPendingIntent(R.id.widget_search, openApp(context, ACTION_SEARCH, 11))
        setOnClickPendingIntent(R.id.widget_link, openApp(context, ACTION_LINK, 12))
        setOnClickPendingIntent(R.id.widget_liked, openApp(context, ACTION_LIKED, 13))
        setOnClickPendingIntent(R.id.widget_logo, openApp(context, null, 14))
    }

    private fun openApp(context: Context, action: String?, code: Int): PendingIntent {
        val intent = Intent(context, MainActivity::class.java)
            .setAction(action ?: Intent.ACTION_MAIN)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        return PendingIntent.getActivity(
            context, code, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }

    /** The same signal a headset button sends, which the playback service already understands. */
    private fun mediaKey(context: Context, key: Int): PendingIntent {
        val intent = Intent(Intent.ACTION_MEDIA_BUTTON)
            .setComponent(ComponentName(context, "com.ryanheise.audioservice.MediaButtonReceiver"))
            .putExtra(Intent.EXTRA_KEY_EVENT, KeyEvent(KeyEvent.ACTION_DOWN, key))
        return PendingIntent.getBroadcast(context, key, intent, PendingIntent.FLAG_IMMUTABLE)
    }

    /** Widgets travel between processes, so the cover is kept small and cropped to a square. */
    private fun cover(path: String, pixels: Int, rounded: Boolean): Bitmap? {
        if (path.isEmpty() || !File(path).isFile) return null
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        var sample = 1
        while (max(bounds.outWidth, bounds.outHeight) / (sample * 2) >= pixels) sample *= 2
        val source = BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
            ?: return null
        // YouTube pictures are letterboxed 4:3, so the middle of the frame is taken, as in the app.
        val shortest = minOf(source.width, source.height)
        val side = if (source.width * 3 == source.height * 4) shortest * 3 / 4 else shortest
        val out = Bitmap.createBitmap(pixels, pixels, if (rounded) Bitmap.Config.ARGB_8888 else Bitmap.Config.RGB_565)
        val canvas = Canvas(out)
        val full = RectF(0f, 0f, pixels.toFloat(), pixels.toFloat())
        if (rounded) canvas.clipPath(Path().apply { addRoundRect(full, pixels * 0.16f, pixels * 0.16f, Path.Direction.CW) })
        val left = (source.width - side) / 2
        val top = (source.height - side) / 2
        canvas.drawBitmap(source, Rect(left, top, left + side, top + side), full, Paint(Paint.FILTER_BITMAP_FLAG))
        source.recycle()
        return out
    }

    /**
     * Draws a widget exactly as the home screen would, for the preview in Settings. The same
     * layouts are used, so the preview cannot drift from the real thing.
     */
    fun renderPreview(context: Context, kind: String, widthDp: Int, heightDp: Int): String {
        val art = Art(context)
        val views = when (kind) {
            "shortcuts" -> shortcuts(context)
            "cover" -> square(context, art)
            else -> stripLayout(context, art, narrow = widthDp < NARROW_DP, short = heightDp < SHORT_DP)
        }
        val density = context.resources.displayMetrics.density
        val width = (widthDp * density).toInt()
        val height = (heightDp * density).toInt()
        val host = FrameLayout(context)
        val view = views.apply(context, host)
        host.addView(view, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        host.measure(
            View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec(height, View.MeasureSpec.EXACTLY),
        )
        host.layout(0, 0, width, height)
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        // The launcher rounds the corners of a widget; the preview does the same.
        val canvas = Canvas(bitmap)
        val radius = 24 * density
        canvas.clipPath(Path().apply {
            addRoundRect(RectF(0f, 0f, width.toFloat(), height.toFloat()), radius, radius, Path.Direction.CW)
        })
        host.draw(canvas)
        val dir = File(context.cacheDir, PREVIEW_DIR).apply { mkdirs() }
        dir.listFiles()?.filter { it.name.startsWith(kind) }?.forEach { it.delete() }
        val file = File(dir, "$kind-${System.currentTimeMillis()}.png")
        file.outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
        bitmap.recycle()
        return file.absolutePath
    }

    /** Asks the launcher to place a widget. Returns false when the launcher cannot. */
    fun pin(context: Context, kind: String): Boolean {
        val manager = AppWidgetManager.getInstance(context)
        if (!manager.isRequestPinAppWidgetSupported) return false
        val provider = when (kind) {
            "shortcuts" -> ShortcutsWidget::class.java
            "cover" -> CoverWidget::class.java
            else -> NowPlayingWidget::class.java
        }
        return manager.requestPinAppWidget(ComponentName(context, provider), null, null)
    }
}

/** Shared by all three widgets: any change redraws all of them from the saved state. */
open class SeitifyWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = WidgetState.refresh(context)

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) =
        WidgetState.refresh(context)
}

class NowPlayingWidget : SeitifyWidget()

class CoverWidget : SeitifyWidget()

class ShortcutsWidget : SeitifyWidget()
