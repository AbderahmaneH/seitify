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
import android.graphics.RectF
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
    private const val COVER_PIXELS = 256
    private const val PREVIEW_DIR = "widget-preview"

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

    fun refresh(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        for (id in manager.getAppWidgetIds(ComponentName(context, NowPlayingWidget::class.java))) {
            manager.updateAppWidget(id, nowPlaying(context))
        }
        for (id in manager.getAppWidgetIds(ComponentName(context, ShortcutsWidget::class.java))) {
            manager.updateAppWidget(id, shortcuts(context))
        }
    }

    fun nowPlaying(context: Context): RemoteViews {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val title = prefs.getString("title", "").orEmpty()
        val views = RemoteViews(context.packageName, R.layout.widget_now_playing)
        views.setTextViewText(R.id.widget_title, title.ifEmpty { context.getString(R.string.widget_idle_title) })
        views.setTextViewText(
            R.id.widget_artist,
            prefs.getString("artist", "").orEmpty().ifEmpty { context.getString(R.string.widget_idle_detail) },
        )
        val cover = prefs.getString("art", "").orEmpty().let { if (it.isEmpty()) null else roundedCover(it) }
        if (cover != null) views.setImageViewBitmap(R.id.widget_cover, cover)
        else views.setImageViewResource(R.id.widget_cover, R.drawable.widget_cover_empty)
        val playing = prefs.getBoolean("playing", false)
        views.setImageViewResource(R.id.widget_play_icon, if (playing) R.drawable.ic_widget_pause else R.drawable.ic_widget_play)
        prefs.getInt("accent", 0).takeIf { it != 0 }?.let { views.setInt(R.id.widget_play_bg, "setColorFilter", it) }
        prefs.getInt("onAccent", 0).takeIf { it != 0 }?.let { views.setInt(R.id.widget_play_icon, "setColorFilter", it) }
        // The record only slides out while music plays, as it does in the app.
        views.setViewVisibility(R.id.widget_record, if (playing) View.VISIBLE else View.INVISIBLE)
        views.setOnClickPendingIntent(R.id.widget_root, openApp(context, null, 0))
        views.setOnClickPendingIntent(R.id.widget_play, mediaKey(context, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE))
        views.setOnClickPendingIntent(R.id.widget_next, mediaKey(context, KeyEvent.KEYCODE_MEDIA_NEXT))
        views.setOnClickPendingIntent(R.id.widget_previous, mediaKey(context, KeyEvent.KEYCODE_MEDIA_PREVIOUS))
        return views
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

    /** Widgets travel between processes, so the cover is kept small and its corners baked in. */
    private fun roundedCover(path: String): Bitmap? {
        val file = File(path)
        if (!file.isFile) return null
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        var sample = 1
        while (max(bounds.outWidth, bounds.outHeight) / (sample * 2) >= COVER_PIXELS) sample *= 2
        val source = BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
            ?: return null
        // YouTube pictures are letterboxed 4:3, so the middle of the frame is taken, as in the app.
        val shortest = minOf(source.width, source.height)
        val side = if (source.width * 3 == source.height * 4) shortest * 3 / 4 else shortest
        val out = Bitmap.createBitmap(COVER_PIXELS, COVER_PIXELS, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val clip = Path().apply {
            addRoundRect(RectF(0f, 0f, COVER_PIXELS.toFloat(), COVER_PIXELS.toFloat()), 36f, 36f, Path.Direction.CW)
        }
        canvas.clipPath(clip)
        val left = (source.width - side) / 2
        val top = (source.height - side) / 2
        canvas.drawBitmap(
            source,
            android.graphics.Rect(left, top, left + side, top + side),
            RectF(0f, 0f, COVER_PIXELS.toFloat(), COVER_PIXELS.toFloat()),
            Paint(Paint.FILTER_BITMAP_FLAG),
        )
        source.recycle()
        return out
    }

    /**
     * Draws a widget exactly as the home screen would, for the preview in Settings. The same
     * RemoteViews are used, so the preview cannot drift from the real thing.
     */
    fun renderPreview(context: Context, kind: String, widthDp: Int, heightDp: Int): String {
        val views = if (kind == "shortcuts") shortcuts(context) else nowPlaying(context)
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
        host.draw(Canvas(bitmap))
        val dir = File(context.cacheDir, PREVIEW_DIR).apply { mkdirs() }
        val file = File(dir, "$kind-${System.currentTimeMillis()}.png")
        dir.listFiles()?.filter { it.name.startsWith(kind) }?.forEach { it.delete() }
        file.outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
        bitmap.recycle()
        return file.absolutePath
    }

    /** Asks the launcher to place a widget. Returns false when the launcher cannot. */
    fun pin(context: Context, kind: String): Boolean {
        val manager = AppWidgetManager.getInstance(context)
        if (!manager.isRequestPinAppWidgetSupported) return false
        val provider = if (kind == "shortcuts") ShortcutsWidget::class.java else NowPlayingWidget::class.java
        return manager.requestPinAppWidget(ComponentName(context, provider), null, null)
    }
}

class NowPlayingWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) manager.updateAppWidget(id, WidgetState.nowPlaying(context))
    }
}

class ShortcutsWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) manager.updateAppWidget(id, WidgetState.shortcuts(context))
    }
}
