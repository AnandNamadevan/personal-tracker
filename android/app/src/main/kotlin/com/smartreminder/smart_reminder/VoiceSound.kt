package com.smartreminder.smart_reminder

import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import java.io.File

/**
 * Publishes a locally-recorded voice clip into MediaStore as a notification
 * sound so the system ringer can play it when a reminder fires — the only
 * route that survives the app being killed. Entries are keyed by the
 * reminder's notification id and kept at a stable content URI across
 * re-records (the bytes are rewritten in place) so the notification channel,
 * whose sound is fixed at creation time, keeps working.
 */
object VoiceSound {
    private const val SUBDIR = "SmartReminder"

    private fun displayName(key: String) = "smartreminder_voice_$key.m4a"

    fun register(context: Context, sourcePath: String, key: String): String? {
        val src = File(sourcePath)
        if (!src.exists()) return null
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            registerScoped(context, src, key)
        } else {
            registerLegacy(context, src, key)
        }
    }

    fun unregister(context: Context, key: String) {
        val name = displayName(key)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                context.contentResolver.delete(
                    MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY),
                    "${MediaStore.Audio.Media.DISPLAY_NAME} = ?",
                    arrayOf(name),
                )
            } else {
                val dir = File(
                    Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_NOTIFICATIONS),
                    SUBDIR,
                )
                File(dir, name).takeIf { it.exists() }?.delete()
                context.contentResolver.delete(
                    MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                    "${MediaStore.Audio.Media.DISPLAY_NAME} = ?",
                    arrayOf(name),
                )
            }
        } catch (_: Exception) {
            // Best effort — a stale entry is harmless.
        }
    }

    private fun registerScoped(context: Context, src: File, key: String): String? {
        val resolver = context.contentResolver
        val collection = MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val name = displayName(key)
        val existing = findExisting(context, name)
        val target: Uri = existing ?: run {
            val values = ContentValues().apply {
                put(MediaStore.Audio.Media.DISPLAY_NAME, name)
                put(MediaStore.Audio.Media.MIME_TYPE, "audio/mp4")
                put(
                    MediaStore.Audio.Media.RELATIVE_PATH,
                    Environment.DIRECTORY_NOTIFICATIONS + "/" + SUBDIR,
                )
                put(MediaStore.Audio.Media.IS_NOTIFICATION, 1)
                put(MediaStore.Audio.Media.IS_ALARM, 1)
                put(MediaStore.Audio.Media.IS_RINGTONE, 0)
                put(MediaStore.Audio.Media.IS_MUSIC, 0)
                put(MediaStore.Audio.Media.IS_PENDING, 1)
            }
            resolver.insert(collection, values) ?: return null
        }
        try {
            resolver.openOutputStream(target, "wt")?.use { out ->
                src.inputStream().use { it.copyTo(out) }
            } ?: return null
        } catch (e: Exception) {
            if (existing == null) resolver.delete(target, null, null)
            return null
        }
        if (existing == null) {
            resolver.update(
                target,
                ContentValues().apply { put(MediaStore.Audio.Media.IS_PENDING, 0) },
                null,
                null,
            )
        }
        return target.toString()
    }

    private fun findExisting(context: Context, name: String): Uri? {
        val collection = MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        context.contentResolver.query(
            collection,
            arrayOf(MediaStore.Audio.Media._ID),
            "${MediaStore.Audio.Media.DISPLAY_NAME} = ?",
            arrayOf(name),
            null,
        )?.use { c ->
            if (c.moveToFirst()) {
                return Uri.withAppendedPath(collection, c.getLong(0).toString())
            }
        }
        return null
    }

    private fun registerLegacy(context: Context, src: File, key: String): String? {
        val name = displayName(key)
        val dir = File(
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_NOTIFICATIONS),
            SUBDIR,
        )
        if (!dir.exists()) dir.mkdirs()
        val dest = File(dir, name)
        try {
            src.inputStream().use { input -> dest.outputStream().use { input.copyTo(it) } }
        } catch (e: Exception) {
            return null
        }
        val resolver = context.contentResolver
        val collection = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        @Suppress("DEPRECATION")
        resolver.delete(
            collection,
            "${MediaStore.Audio.Media.DATA} = ?",
            arrayOf(dest.absolutePath),
        )
        val values = ContentValues().apply {
            @Suppress("DEPRECATION")
            put(MediaStore.Audio.Media.DATA, dest.absolutePath)
            put(MediaStore.Audio.Media.DISPLAY_NAME, name)
            put(MediaStore.Audio.Media.MIME_TYPE, "audio/mp4")
            put(MediaStore.Audio.Media.IS_NOTIFICATION, 1)
            put(MediaStore.Audio.Media.IS_ALARM, 1)
            put(MediaStore.Audio.Media.IS_RINGTONE, 0)
            put(MediaStore.Audio.Media.IS_MUSIC, 0)
        }
        return resolver.insert(collection, values)?.toString()
    }
}
