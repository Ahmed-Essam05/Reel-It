package com.example.tiktok_video_gallery

import android.content.Context
import android.database.Cursor
import android.os.Build
import android.provider.MediaStore
import android.provider.MediaStore.Video.Media as Video

/** All access is serialized on MainActivity's library worker. */
class CatalogReader(private val context: Context, private val photo: Boolean = false) {
    private val collection = if (photo) MediaStore.Images.Media.EXTERNAL_CONTENT_URI else Video.EXTERNAL_CONTENT_URI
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
        checkNotNull(context.contentResolver.query(collection,
            arrayOf(Video._ID), null, null, null)).use {
            while (it.moveToNext()) result.add(it.getString(0))
        }
        return result
    }

    fun item(id: String): Map<String, Any?>? = page("date", id = id).firstOrNull()

    fun page(order: String?, since: Long? = null, id: String? = null): List<Map<String, Any?>> {
        if (order != null) {
            close()
            val columns = mutableListOf(Video._ID, Video.DISPLAY_NAME, Video.SIZE,
                Video.DATE_TAKEN, Video.DATE_ADDED, Video.DATE_MODIFIED, if (photo) MediaStore.Images.Media.ORIENTATION else Video.DURATION,
                Video.WIDTH, Video.HEIGHT, Video.MIME_TYPE)
            columns.add(if (Build.VERSION.SDK_INT >= 29) Video.RELATIVE_PATH else Video.DATA)
            columns.add(Video.BUCKET_DISPLAY_NAME)
            val sort = when (order) {
                "oldest" -> "${Video.DATE_TAKEN} ASC"
                "size" -> "${Video.SIZE} DESC"
                "name" -> "${Video.DISPLAY_NAME} ASC"
                else -> "${Video.DATE_TAKEN} DESC"
            }
            val filter = when {
                id != null -> "${Video._ID} = ?"
                since != null -> "generation_modified > ?"
                else -> null
            }
            val args = (id ?: since?.toString())?.let { arrayOf(it) }
            cursor = context.contentResolver.query(collection,
                columns.toTypedArray(), filter, args, "$sort, ${Video._ID} DESC")
        }
        val c = checkNotNull(cursor)
        val rows = mutableListOf<Map<String, Any?>>()
        val limit = if (order == null) 512 else 60
        while (rows.size < limit && c.moveToNext()) {
            val taken = c.getLong(3) / 1000
            val row = mutableMapOf<String, Any?>(
                "id" to c.getString(0), "title" to c.getString(1), "bytes" to c.getLong(2),
                "created" to (if (taken > 0) taken else c.getLong(4)), "modified" to c.getLong(5),
                "duration" to if (photo) 0L else c.getLong(6) / 1000, "width" to c.getInt(7), "height" to c.getInt(8),
                "mime" to c.getString(9), "folder" to if (Build.VERSION.SDK_INT >= 29) c.getString(10)
                else c.getString(10)?.substringBeforeLast('/')
            )
            if (photo) row["orientation"] = c.getInt(6)
            if ((row["folder"] as? String).isNullOrBlank()) row["folder"] = c.getString(11)
            rows.add(row)
        }
        if (rows.size < limit) close()
        return rows
    }
}
