package com.example.tiktok_video_gallery

import android.app.RecoverableSecurityException
import android.app.WallpaperManager
import com.bumptech.glide.Glide
import com.bumptech.glide.load.engine.DiskCacheStrategy
import android.content.ClipData
import android.content.ContentUris
import android.content.ContentValues
import android.content.Intent
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.provider.Settings
import android.view.WindowManager
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import java.util.concurrent.Executors
import java.io.ByteArrayOutputStream
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val REQUEST_DELETE = 4082
        private const val REQUEST_RENAME = 4081
        private const val CHANNEL = "com.example.tiktok_video_gallery/media_actions"
    }

    private fun mediaUri(key: String): Uri {
        val collection = if (key.startsWith("p:")) MediaStore.Images.Media.EXTERNAL_CONTENT_URI
            else MediaStore.Video.Media.EXTERNAL_CONTENT_URI
        return ContentUris.withAppendedId(collection, key.removePrefix("p:").toLong())
    }

    private data class Delete(val keys: List<String>, val result: MethodChannel.Result,
                              val removed: MutableList<String> = mutableListOf())
    private var pendingDelete: Delete? = null

    private fun finishDelete(request: Delete) = runOnUiThread {
        if (pendingDelete === request) {
            pendingDelete = null
            request.result.success(request.removed)
        }
    }

    private fun deleteBatch(request: Delete, approved: Boolean = false) {
        libraryWorker.execute {
            try {
                if (Build.VERSION.SDK_INT >= 30 && !(Build.VERSION.SDK_INT >= 31 && MediaStore.canManageMedia(this))) {
                    val intent = MediaStore.createDeleteRequest(contentResolver, request.keys.map(::mediaUri))
                    askDelete(request, intent)
                    return@execute
                }
                while (request.removed.size < request.keys.size) {
                    val key = request.keys[request.removed.size]
                    try {
                        if (contentResolver.delete(mediaUri(key), null, null) <= 0) break
                        request.removed.add(key)
                    } catch (e: SecurityException) {
                        if (Build.VERSION.SDK_INT == 29 && e is RecoverableSecurityException && !approved) {
                            askDelete(request, e.userAction.actionIntent)
                            return@execute
                        }
                        if (Build.VERSION.SDK_INT >= 30) {
                            askDelete(request, MediaStore.createDeleteRequest(contentResolver,
                                request.keys.drop(request.removed.size).map(::mediaUri)))
                            return@execute
                        }
                        break
                    }
                }
            } catch (_: Exception) {
                // Return only completed operations. Never repeat a cancelled prompt.
            }
            finishDelete(request)
        }
    }

    private fun askDelete(request: Delete, intent: android.app.PendingIntent) = runOnUiThread {
        if (pendingDelete === request) try {
            startIntentSenderForResult(intent.intentSender, REQUEST_DELETE, null, 0, 0, 0)
        } catch (_: Exception) {
            finishDelete(request)
        }
    }

    private data class Rename(val uri: Uri, val name: String, val result: MethodChannel.Result)
    private var pendingRename: Rename? = null

    private fun rename(request: Rename, canPrompt: Boolean = true) {
        libraryWorker.execute {
            try {
                val values = ContentValues().apply {
                    put(MediaStore.Video.Media.DISPLAY_NAME, request.name)
                }
                val count = contentResolver.update(request.uri, values, null, null)
                request.result.success(count > 0)
            } catch (error: SecurityException) {
                if (canPrompt && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    runOnUiThread { requestRenameAccess(request, error) }
                } else {
                    request.result.success(false)
                }
            } catch (error: Exception) {
                request.result.success(false)
            }
        }
    }

    // Android may require write consent for a video owned by another app.
    private fun requestRenameAccess(request: Rename, error: SecurityException) {
        if (isDestroyed || isFinishing || pendingRename != null) {
            request.result.success(false)
            return
        }
        try {
            val consent = when {
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.R ->
                    MediaStore.createWriteRequest(contentResolver, listOf(request.uri))
                Build.VERSION.SDK_INT == Build.VERSION_CODES.Q && error is RecoverableSecurityException ->
                    error.userAction.actionIntent
                else -> {
                    request.result.success(false)
                    return
                }
            }
            pendingRename = request
            startIntentSenderForResult(consent.intentSender, REQUEST_RENAME, null, 0, 0, 0)
        } catch (error: Exception) {
            pendingRename = null
            request.result.success(false)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQUEST_DELETE) {
            val request = pendingDelete ?: return
            if (resultCode == RESULT_OK && Build.VERSION.SDK_INT == 29) {
                deleteBatch(request, true)
                return
            }
            if (resultCode == RESULT_OK) {
                request.removed.addAll(request.keys.drop(request.removed.size))
            }
            finishDelete(request)
            return
        }
        if (requestCode != REQUEST_RENAME) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val request = pendingRename ?: return
        pendingRename = null
        if (resultCode == RESULT_OK) rename(request, canPrompt = false)
        else request.result.success(false)
    }

    private val previewWorker = Executors.newSingleThreadExecutor()
    private val catalog = CatalogReader(this)
    private val photos = CatalogReader(this, true)
    private val imageWorker = Executors.newFixedThreadPool(2)
    @Volatile private var previewEpoch = 0
    private val libraryWorker = Executors.newSingleThreadExecutor()
    // Accessed only on previewWorker.
    private var previewSession: Int? = null
    private var retriever: MediaMetadataRetriever? = null

    private fun closePreview() {
        try {
            retriever?.release()
        } finally {
            retriever = null
            previewSession = null
        }
    }

    private fun previewFrame(session: Int, id: Long, positionMs: Long): ByteArray? {
        if (previewSession != session) {
            closePreview()
            retriever = MediaMetadataRetriever()
            val uri = ContentUris.withAppendedId(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, id)
            retriever!!.setDataSource(this, uri)
            previewSession = session
        }
        val reader = retriever ?: return null
        val time = positionMs * 1000L
        val option = MediaMetadataRetriever.OPTION_CLOSEST_SYNC
        val frame = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            reader.getScaledFrameAtTime(time, option, 240, 240)
        } else {
            val original = reader.getFrameAtTime(time, option) ?: return null
            val scale = 240f / maxOf(original.width, original.height)
            if (scale >= 1f) original else try {
                Bitmap.createScaledBitmap(original, maxOf(1, (original.width * scale).toInt()),
                    maxOf(1, (original.height * scale).toInt()), true)
            } finally {
                original.recycle()
            }
        } ?: return null
        return try {
            ByteArrayOutputStream().use { out ->
                frame.compress(Bitmap.CompressFormat.JPEG, 70, out)
                out.toByteArray()
            }
        } finally {
            frame.recycle()
        }
    }

    override fun onDestroy() {
        pendingDelete?.let { finishDelete(it) }
        imageWorker.shutdownNow()
        pendingRename?.result?.success(false)
        pendingRename = null
        previewWorker.execute { closePreview() }
        previewWorker.shutdown()
        libraryWorker.execute { catalog.close(); photos.close() }
        libraryWorker.shutdown()
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "fullscreen" -> {
                        val bars = WindowCompat.getInsetsController(window, window.decorView)
                        if (call.arguments == true) {
                            bars.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                            bars.hide(WindowInsetsCompat.Type.systemBars())
                        } else {
                            bars.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_DEFAULT
                            bars.show(WindowInsetsCompat.Type.systemBars())
                        }
                        result.success(null)
                    }

                    "setKeepScreenOn" -> {
                        val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                        if (call.arguments == true) window.addFlags(flag)
                        else window.clearFlags(flag)
                        result.success(null)
                    }

                    "canManageMedia" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            result.success(MediaStore.canManageMedia(this))
                        } else {
                            result.success(true)
                        }
                    }

                    "requestManageMedia" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            val intent = Intent(
                                Settings.ACTION_REQUEST_MANAGE_MEDIA,
                                Uri.parse("package:$packageName")
                            )
                            startActivity(intent)
                            result.success(true)
                        } else {
                            result.success(false)
                        }
                    }

                    "deleteMedia" -> {
                        val keys = call.argument<List<String>>("ids").orEmpty()
                        if (keys.isEmpty() || pendingDelete != null) result.success(emptyList<String>())
                        else {
                            val request = Delete(keys, result)
                            pendingDelete = request
                            deleteBatch(request)
                        }
                    }

                    "wallpaper" -> try {
                        val key = call.arguments as String
                        require(key.startsWith("p:"))
                        val intent = WallpaperManager.getInstance(this).getCropAndSetWallpaperIntent(mediaUri(key))
                        startActivity(intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }

                    "cancelPhotos" -> {
                        previewEpoch++
                        result.success(null)
                    }

                    "photoPreview" -> {
                        val epoch = previewEpoch
                        val key = call.argument<String>("id")!!
                        val size = call.argument<Int>("size")!!.coerceIn(1, 3072)
                        imageWorker.execute {
                            if (epoch != previewEpoch) {
                                result.success(null)
                                return@execute
                            }
                            try {
                                val glide = Glide.with(applicationContext)
                                val target = glide.asBitmap().load(mediaUri(key)).fitCenter()
                                    .diskCacheStrategy(DiskCacheStrategy.NONE).skipMemoryCache(true)
                                    .submit(size, size)
                                try {
                                    val bitmap = target.get()
                                    result.success(if (epoch != previewEpoch) null else ByteArrayOutputStream().use {
                                        bitmap.compress(Bitmap.CompressFormat.JPEG, 94, it)
                                        it.toByteArray()
                                    })
                                } finally { glide.clear(target) }
                            } catch (_: Exception) { result.success(null) }
                        }
                    }

                    "shareVideo", "shareVideos" -> {
                        try {
                            val ids = call.argument<List<String>>("ids")
                                ?: listOfNotNull(call.argument<String>("id"))
                            require(ids.isNotEmpty())
                            val videos = ids.mapTo(ArrayList(), ::mediaUri)
                            val mime = when {
                                videos.size == 1 -> contentResolver.getType(videos.first())
                                    ?: if (ids.first().startsWith("p:")) "image/*" else "video/*"
                                ids.all { it.startsWith("p:") } -> "image/*"
                                ids.none { it.startsWith("p:") } -> "video/*"
                                else -> "*/*"
                            }
                            val multiple = videos.size > 1
                            val shareIntent = Intent(if (multiple) Intent.ACTION_SEND_MULTIPLE else Intent.ACTION_SEND).apply {
                                type = mime
                                if (multiple) {
                                    putParcelableArrayListExtra(Intent.EXTRA_STREAM, videos)
                                } else {
                                    putExtra(Intent.EXTRA_STREAM, videos.first())
                                    call.argument<String>("title")?.let { putExtra(Intent.EXTRA_SUBJECT, it) }
                                }
                                clipData = ClipData.newRawUri("Video", videos.first()).also { clip ->
                                    videos.drop(1).forEach { clip.addItem(ClipData.Item(it)) }
                                }
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            startActivity(Intent.createChooser(shareIntent, "Share"))
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }

                    "renameVideo" -> {
                        val key = call.argument<String>("id")
                        val name = call.argument<String>("newName")?.trim()
                        if (key?.removePrefix("p:")?.toLongOrNull() == null || name.isNullOrEmpty()) {
                            result.success(false)
                        } else {
                            rename(Rename(mediaUri(key), name, result))
                        }
                    }

                    "mediaInfo" -> libraryWorker.execute {
                        val key = call.arguments as String
                        val reader = CatalogReader(this, key.startsWith("p:"))
                        try {
                            result.success(reader.item(key.removePrefix("p:")))
                        } catch (_: Exception) {
                            result.success(null)
                        } finally {
                            reader.close()
                        }
                    }

                    "photoCatalogPage", "photoCatalogDelta", "photoIds", "photoCloseCatalog",
                    "catalogPage", "catalogDelta", "videoIds", "catalogRevision", "closeCatalog" -> libraryWorker.execute {
                        val reader = if (call.method.startsWith("photo")) photos else catalog
                        try {
                            when (call.method) {
                                "photoIds", "videoIds" -> result.success(reader.videoIds())
                                "photoCatalogDelta", "catalogDelta" -> result.success(reader.page("date", (call.arguments as Number).toLong()))
                                "catalogRevision" -> result.success(catalog.revision())
                                "photoCatalogPage", "catalogPage" -> result.success(reader.page(call.arguments as String?))
                                else -> {
                                    reader.close()
                                    result.success(null)
                                }
                            }
                        } catch (e: Exception) {
                            reader.close()
                            result.error("media_query", e.message, null)
                        }
                    }

                    "photoSizes", "videoSizes" -> libraryWorker.execute {
                        val photo = call.method == "photoSizes"
                        try {
                            val sizes = HashMap<String, Long>()
                            val columns = arrayOf(MediaStore.Video.Media._ID, MediaStore.Video.Media.SIZE)
                            contentResolver.query(if (photo) MediaStore.Images.Media.EXTERNAL_CONTENT_URI else MediaStore.Video.Media.EXTERNAL_CONTENT_URI,
                                columns, null, null, null)?.use { cursor ->
                                while (cursor.moveToNext()) sizes[(if (photo) "p:" else "") + cursor.getString(0)] = cursor.getLong(1)
                            }
                            result.success(sizes)
                        } catch (e: Exception) {
                            result.error("media_query", e.message, null)
                        }
                    }

                    "getVideoFrame" -> {
                        val session = call.argument<Int>("session")
                        val id = call.argument<String>("id")?.toLongOrNull()
                        val ms = call.argument<Number>("positionMs")?.toLong()
                        if (session == null || id == null || ms == null) {
                            result.success(null)
                        } else previewWorker.execute {
                            try {
                                result.success(previewFrame(session, id, ms))
                            } catch (e: Exception) {
                                closePreview()
                                result.success(null)
                            }
                        }
                    }

                    "endFrameSession" -> previewWorker.execute {
                        if (previewSession == call.arguments) closePreview()
                        result.success(null)
                    }

                    else -> result.notImplemented()
                }
            }
    }
}
