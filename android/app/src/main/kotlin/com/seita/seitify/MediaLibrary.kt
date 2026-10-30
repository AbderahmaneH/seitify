package com.seita.seitify

import android.content.ContentUris
import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import android.provider.MediaStore
import android.util.Size
import java.io.File
import java.io.IOException

/** Reads audio and video files from the phone's media index. */
object MediaLibrary {
    fun scan(context: Context, minSeconds: Int): List<Map<String, Any?>> =
        query(context, video = false, minSeconds) + query(context, video = true, minSeconds)

    private fun query(context: Context, video: Boolean, minSeconds: Int): List<Map<String, Any?>> {
        val collection =
            if (video) MediaStore.Video.Media.EXTERNAL_CONTENT_URI
            else MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        val columns = arrayOf(
            "_id", "title", "artist", "album", "duration", "date_added", "bucket_display_name",
        ) + if (video) emptyArray() else arrayOf("album_id")
        val selection = (if (video) "" else "is_music != 0 AND ") + "duration >= ?"
        val rows = mutableListOf<Map<String, Any?>>()
        context.contentResolver.query(
            collection, columns, selection, arrayOf((minSeconds * 1000).toString()), "date_added DESC",
        )?.use { c ->
            val albumId = c.getColumnIndex("album_id")
            while (c.moveToNext()) {
                val id = c.getLong(0)
                rows += mapOf(
                    "id" to "${if (video) "video" else "audio"}:$id",
                    "uri" to ContentUris.withAppendedId(collection, id).toString(),
                    "title" to c.getString(1),
                    "artist" to c.getString(2),
                    "album" to c.getString(3),
                    "duration" to c.getLong(4),
                    "added" to c.getLong(5),
                    "folder" to c.getString(6),
                    "albumId" to if (albumId >= 0) c.getLong(albumId) else 0L,
                    "isVideo" to video,
                )
            }
        }
        return rows
    }

    /** Writes cover art (or a video frame) to the cache and returns its path, or null if there is none. */
    fun artwork(context: Context, uri: String, id: String): String? {
        val dir = File(context.cacheDir, "art").apply { mkdirs() }
        val file = File(dir, "${id.replace(':', '_')}.jpg")
        if (file.length() > 0) return file.path
        return try {
            val bitmap = context.contentResolver.loadThumbnail(Uri.parse(uri), Size(512, 512), null)
            file.outputStream().use { bitmap.compress(Bitmap.CompressFormat.JPEG, 85, it) }
            file.path
        } catch (e: IOException) {
            null
        }
    }
}
