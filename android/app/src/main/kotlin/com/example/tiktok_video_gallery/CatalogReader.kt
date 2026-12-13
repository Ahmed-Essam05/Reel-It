package com.example.tiktok_video_gallery

import android.content.Context
import android.database.Cursor
import android.os.Build
import android.provider.MediaStore
import android.provider.MediaStore.Video.Media as Video

/** All access is serialized on MainActivity's library worker. */
class CatalogReader(private val context: Context) {
    private var cursor: Cursor? = null

    fun close() {
        cursor?.close()
        cursor = null
    }

    // A volume can be removed or rebuilt independently of the others.
    fun revision(): String? {
        if (Build.VERSION.SDK_INT < 30) return null
        return MediaStore.getExternalVolumeNames(context).sorted().joinToString("|") {
            "$it:${MediaStore.getVersion(context, it)}:${MediaStore.getGeneration(context, it)}"
        }.ifEmpty { null }
    }

    // Deleted items do not appear in a generation query.
    fun videoIds(): List<String> {
        val result = mutableListOf<String>()
        checkNotNull(context.contentResolver.query(Video.EXTERNAL_CONTENT_URI,
            arrayOf(Video._ID), null, null, null)).use {
            while (it.moveToNext()) result.add(it.getString(0))
        }
        return result
    }

    fun page(order: String?, since: Long? = null): List<Map<String, Any?>> {
        if (order != null) {
            close()
            val columns = mutableListOf(Video._ID, Video.DISPLAY_NAME, Video.SIZE,
                Video.DATE_TAKEN, Video.DATE_ADDED, Video.DATE_MODIFIED, Video.DURATION,
                Video.WIDTH, Video.HEIGHT, Video.MIME_TYPE)
            columns.add(if (Build.VERSION.SDK_INT >= 29) Video.RELATIVE_PATH else Video.DATA)
            val sort = when (order) {
                "size" -> "${Video.SIZE} DESC"
                "name" -> "${Video.DISPLAY_NAME} ASC"
                else -> "${Video.DATE_TAKEN} DESC"
            }
            val filter = if (since == null) null else "generation_modified > ?"
            val args = since?.let { arrayOf(it.toString()) }
            cursor = context.contentResolver.query(Video.EXTERNAL_CONTENT_URI,
                columns.toTypedArray(), filter, args, "$sort, ${Video._ID} DESC")
        }
        val c = checkNotNull(cursor)
        val rows = mutableListOf<Map<String, Any?>>()
        val limit = if (order == null) 512 else 60
        while (rows.size < limit && c.moveToNext()) {
            val taken = c.getLong(3) / 1000
            rows.add(mapOf(
                "id" to c.getString(0), "title" to c.getString(1), "bytes" to c.getLong(2),
                "created" to (if (taken > 0) taken else c.getLong(4)), "modified" to c.getLong(5),
                "duration" to c.getLong(6) / 1000, "width" to c.getInt(7), "height" to c.getInt(8),
                "mime" to c.getString(9), "folder" to if (Build.VERSION.SDK_INT >= 29) c.getString(10)
                else c.getString(10)?.substringBeforeLast('/')
            ))
        }
        if (rows.size < limit) close()
        return rows
    }
}
