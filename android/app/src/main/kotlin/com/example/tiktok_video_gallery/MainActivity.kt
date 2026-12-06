package com.example.tiktok_video_gallery

import android.content.ContentUris
import android.content.ContentValues
import android.content.Intent
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.provider.Settings
import java.io.ByteArrayOutputStream
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.example.tiktok_video_gallery/media_actions"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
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

                    "deleteVideo" -> {
                        val id = call.argument<String>("id")?.toLongOrNull()
                        if (id == null) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                            MediaStore.canManageMedia(this)
                        ) {
                            try {
                                val uri = ContentUris.withAppendedId(
                                    MediaStore.Video.Media.EXTERNAL_CONTENT_URI,
                                    id
                                )
                                val deletedRows = contentResolver.delete(uri, null, null)
                                result.success(deletedRows > 0)
                            } catch (e: SecurityException) {
                                result.success(false)
                            }
                        } else {
                            result.success(false)
                        }
                    }

                    "shareVideo" -> {
                        val id = call.argument<String>("id")?.toLongOrNull()
                        val title = call.argument<String>("title")
                        if (id == null) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        try {
                            val uri = ContentUris.withAppendedId(
                                MediaStore.Video.Media.EXTERNAL_CONTENT_URI,
                                id
                            )
                            val shareIntent = Intent(Intent.ACTION_SEND).apply {
                                type = "video/*"
                                putExtra(Intent.EXTRA_STREAM, uri)
                                if (!title.isNullOrBlank()) {
                                    putExtra(Intent.EXTRA_SUBJECT, title)
                                }
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            val chooser = Intent.createChooser(shareIntent, "Share video")
                            chooser.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            startActivity(chooser)
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }

                    "renameVideo" -> {
                        val id = call.argument<String>("id")?.toLongOrNull()
                        val newName = call.argument<String>("newName")?.trim()
                        if (id == null || newName.isNullOrEmpty()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        try {
                            val uri = ContentUris.withAppendedId(
                                MediaStore.Video.Media.EXTERNAL_CONTENT_URI,
                                id
                            )
                            val values = ContentValues().apply {
                                put(MediaStore.Video.Media.DISPLAY_NAME, newName)
                            }
                            val updatedRows = contentResolver.update(uri, values, null, null)
                            result.success(updatedRows > 0)
                        } catch (e: SecurityException) {
                            result.success(false)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }

                    "getVideoFrame" -> {
                        val id = call.argument<String>("id")?.toLongOrNull()
                        val positionMs = call.argument<Number>("positionMs")?.toLong()
                        if (id == null || positionMs == null) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        Thread {
                            var retriever: MediaMetadataRetriever? = null
                            try {
                                val uri = ContentUris.withAppendedId(
                                    MediaStore.Video.Media.EXTERNAL_CONTENT_URI,
                                    id
                                )
                                retriever = MediaMetadataRetriever()
                                retriever.setDataSource(this, uri)
                                val bitmap = retriever.getFrameAtTime(
                                    positionMs * 1000L,
                                    MediaMetadataRetriever.OPTION_CLOSEST_SYNC
                                )
                                if (bitmap == null) {
                                    runOnUiThread { result.success(null) }
                                    return@Thread
                                }
                                val maxDim = 240
                                val scale = minOf(
                                    maxDim.toFloat() / bitmap.width,
                                    maxDim.toFloat() / bitmap.height,
                                    1f
                                )
                                val target = if (scale < 1f) {
                                    Bitmap.createScaledBitmap(
                                        bitmap,
                                        (bitmap.width * scale).toInt().coerceAtLeast(1),
                                        (bitmap.height * scale).toInt().coerceAtLeast(1),
                                        true
                                    )
                                } else {
                                    bitmap
                                }
                                val out = ByteArrayOutputStream()
                                target.compress(Bitmap.CompressFormat.JPEG, 70, out)
                                val bytes = out.toByteArray()
                                if (target !== bitmap) {
                                    target.recycle()
                                }
                                bitmap.recycle()
                                runOnUiThread { result.success(bytes) }
                            } catch (e: Exception) {
                                runOnUiThread { result.success(null) }
                            } finally {
                                try {
                                    retriever?.release()
                                } catch (_: Exception) {}
                            }
                        }.start()
                    }

                    else -> result.notImplemented()
                }
            }
    }
}
