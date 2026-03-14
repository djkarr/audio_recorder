package com.example.audio_recorder

import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.media.MediaRecorder
import android.os.Build
import android.os.SystemClock
import android.provider.MediaStore
import java.io.File
import java.io.FileInputStream
import java.io.IOException
import java.util.Locale

object RecorderManager {
    private var recorder: MediaRecorder? = null
    private var state: RecorderState = RecorderState.IDLE
    private var tempPath: String? = null
    private var totalMs: Long = 0L
    private var segmentStartMs: Long = 0L

    fun getState(): RecorderState = state

    fun getElapsedMs(): Long {
        return when (state) {
            RecorderState.RECORDING -> totalMs + (SystemClock.elapsedRealtime() - segmentStartMs)
            RecorderState.PAUSED -> totalMs
            RecorderState.IDLE -> 0L
            RecorderState.STOPPED -> totalMs
        }
    }

    @Synchronized
    fun startRecording(context: Context, sampleRate: Int, bitrate: Int) {
        if (state == RecorderState.RECORDING || state == RecorderState.PAUSED) {
            throw IllegalStateException("Recording already active")
        }

        cleanupSessionFiles()

        val file = File(context.cacheDir, "session_${System.currentTimeMillis()}.m4a")
        tempPath = file.absolutePath
        totalMs = 0L
        segmentStartMs = SystemClock.elapsedRealtime()

        val nextRecorder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            MediaRecorder(context)
        } else {
            MediaRecorder()
        }

        nextRecorder.apply {
            setAudioSource(MediaRecorder.AudioSource.MIC)
            setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            setAudioChannels(1)
            setAudioSamplingRate(sampleRate)
            setAudioEncodingBitRate(bitrate)
            setOutputFile(file.absolutePath)
            prepare()
            start()
        }

        recorder = nextRecorder
        state = RecorderState.RECORDING
        RecordingForegroundService.start(context, paused = false)
    }

    @Synchronized
    fun pauseRecording(context: Context) {
        if (state != RecorderState.RECORDING) {
            return
        }
        recorder?.pause()
        totalMs += SystemClock.elapsedRealtime() - segmentStartMs
        state = RecorderState.PAUSED
        RecordingForegroundService.start(context, paused = true)
    }

    @Synchronized
    fun resumeRecording(context: Context) {
        if (state != RecorderState.PAUSED) {
            return
        }
        recorder?.resume()
        segmentStartMs = SystemClock.elapsedRealtime()
        state = RecorderState.RECORDING
        RecordingForegroundService.start(context, paused = false)
    }

    @Synchronized
    fun prepareStop(context: Context): Map<String, Any> {
        if (state == RecorderState.RECORDING) {
            pauseRecording(context)
        }
        return mapOf(
            "state" to state.value,
            "elapsedMs" to getElapsedMs(),
            "tempPath" to (tempPath ?: "")
        )
    }

    @Synchronized
    fun finalizeStop(context: Context): Map<String, Any> {
        if (state != RecorderState.PAUSED && state != RecorderState.RECORDING) {
            throw IllegalStateException("No active session")
        }

        if (state == RecorderState.RECORDING) {
            totalMs += SystemClock.elapsedRealtime() - segmentStartMs
        }

        stopAndReleaseRecorder()
        state = RecorderState.STOPPED
        RecordingForegroundService.stop(context)

        return mapOf(
            "tempPath" to (tempPath ?: throw IllegalStateException("Missing temporary file")),
            "elapsedMs" to totalMs
        )
    }

    @Synchronized
    fun discardCurrent(context: Context) {
        stopAndReleaseRecorder()
        cleanupSessionFiles()
        RecordingForegroundService.stop(context)
        state = RecorderState.IDLE
        totalMs = 0L
        segmentStartMs = 0L
    }

    @Synchronized
    fun cleanupFile(path: String) {
        val file = File(path)
        if (file.exists()) {
            file.delete()
        }
    }

    @Synchronized
    fun saveToMediaStore(
        context: Context,
        sourcePath: String,
        desiredBaseName: String,
        extension: String,
        mimeType: String
    ): Map<String, Any> {
        val source = File(sourcePath)
        if (!source.exists()) {
            throw IOException("Source file not found")
        }

        val resolver = context.contentResolver
        val collection = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        val relativePath = "Music/DK Audio Recorder/"
        val displayName = uniqueDisplayName(resolver, relativePath, desiredBaseName, extension)

        val values = ContentValues().apply {
            put(MediaStore.Audio.Media.DISPLAY_NAME, displayName)
            put(MediaStore.Audio.Media.MIME_TYPE, mimeType)
            put(MediaStore.Audio.Media.RELATIVE_PATH, relativePath)
            put(MediaStore.Audio.Media.IS_MUSIC, 1)
            put(MediaStore.Audio.Media.IS_PENDING, 1)
        }

        val uri = resolver.insert(collection, values) ?: throw IOException("MediaStore insert failed")

        resolver.openOutputStream(uri)?.use { output ->
            FileInputStream(source).use { input ->
                input.copyTo(output)
            }
        } ?: throw IOException("Failed to open MediaStore output stream")

        val completeValues = ContentValues().apply {
            put(MediaStore.Audio.Media.IS_PENDING, 0)
        }
        resolver.update(uri, completeValues, null, null)

        clearStoppedSession(sourcePath)

        return mapOf(
            "uri" to uri.toString(),
            "displayName" to displayName
        )
    }

    @Synchronized
    fun listRecordings(context: Context): List<Map<String, Any>> {
        val resolver = context.contentResolver
        val collection = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI

        val projection = arrayOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.DISPLAY_NAME,
            MediaStore.Audio.Media.DURATION,
            MediaStore.Audio.Media.DATE_ADDED,
            MediaStore.Audio.Media.RELATIVE_PATH
        )

        val selection = "${MediaStore.Audio.Media.RELATIVE_PATH} = ?"
        val selectionArgs = arrayOf("Music/DK Audio Recorder/")
        val sortOrder = "${MediaStore.Audio.Media.DATE_ADDED} DESC"

        val items = mutableListOf<Map<String, Any>>()
        resolver.query(collection, projection, selection, selectionArgs, sortOrder)?.use { cursor ->
            val idIndex = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
            val nameIndex = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DISPLAY_NAME)
            val durationIndex = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)
            val dateAddedIndex = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DATE_ADDED)

            while (cursor.moveToNext()) {
                val id = cursor.getLong(idIndex)
                val displayName = cursor.getString(nameIndex)
                val durationMs = cursor.getLong(durationIndex)
                val dateAddedMillis = cursor.getLong(dateAddedIndex) * 1000L
                val uri = ContentUris.withAppendedId(collection, id)

                items.add(
                    mapOf(
                        "id" to id,
                        "displayName" to displayName,
                        "durationMs" to durationMs,
                        "dateAddedMillis" to dateAddedMillis,
                        "uri" to uri.toString()
                    )
                )
            }
        }
        return items
    }

    @Synchronized
    fun renameRecording(context: Context, id: Long, desiredBaseName: String) {
        val resolver = context.contentResolver
        val itemUri = ContentUris.withAppendedId(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, id)

        val projection = arrayOf(
            MediaStore.Audio.Media.DISPLAY_NAME,
            MediaStore.Audio.Media.RELATIVE_PATH
        )

        var currentDisplayName: String? = null
        var relativePath = "Music/DK Audio Recorder/"

        resolver.query(itemUri, projection, null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) {
                val nameIndex = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DISPLAY_NAME)
                val pathIndex = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.RELATIVE_PATH)
                currentDisplayName = cursor.getString(nameIndex)
                relativePath = cursor.getString(pathIndex) ?: relativePath
            }
        }

        val name = currentDisplayName ?: throw IllegalStateException("Recording not found")
        val ext = fileExtension(name)
        val uniqueName = uniqueDisplayName(resolver, relativePath, desiredBaseName, ext, id)

        val values = ContentValues().apply {
            put(MediaStore.Audio.Media.DISPLAY_NAME, uniqueName)
        }

        resolver.update(itemUri, values, null, null)
    }

    @Synchronized
    fun deleteRecordings(context: Context, ids: List<Long>) {
        val resolver = context.contentResolver
        ids.forEach { id ->
            val uri = ContentUris.withAppendedId(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, id)
            resolver.delete(uri, null, null)
        }
    }

    private fun clearStoppedSession(savedPath: String) {
        if (state == RecorderState.STOPPED && tempPath != null) {
            if (tempPath == savedPath) {
                tempPath = null
            }
            state = RecorderState.IDLE
            totalMs = 0L
            segmentStartMs = 0L
        }
    }

    private fun cleanupSessionFiles() {
        tempPath?.let {
            val file = File(it)
            if (file.exists()) {
                file.delete()
            }
        }
        tempPath = null
    }

    private fun stopAndReleaseRecorder() {
        val active = recorder ?: return
        try {
            active.stop()
        } catch (_: Exception) {
        }
        try {
            active.reset()
            active.release()
        } catch (_: Exception) {
        }
        recorder = null
    }

    private fun uniqueDisplayName(
        resolver: android.content.ContentResolver,
        relativePath: String,
        desiredBaseName: String,
        extension: String,
        excludeId: Long? = null
    ): String {
        val safeBase = sanitizeBaseName(desiredBaseName)
        var candidate = "$safeBase.$extension"
        var counter = 1
        while (displayNameExists(resolver, relativePath, candidate, excludeId)) {
            candidate = String.format(Locale.US, "%s(%d).%s", safeBase, counter, extension)
            counter += 1
        }
        return candidate
    }

    private fun displayNameExists(
        resolver: android.content.ContentResolver,
        relativePath: String,
        displayName: String,
        excludeId: Long?
    ): Boolean {
        val projection = arrayOf(MediaStore.Audio.Media._ID)
        val selection = "${MediaStore.Audio.Media.RELATIVE_PATH} = ? AND ${MediaStore.Audio.Media.DISPLAY_NAME} = ?"
        val selectionArgs = arrayOf(relativePath, displayName)

        resolver.query(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, projection, selection, selectionArgs, null)
            ?.use { cursor ->
                while (cursor.moveToNext()) {
                    val currentId = cursor.getLong(cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID))
                    if (excludeId == null || currentId != excludeId) {
                        return true
                    }
                }
            }
        return false
    }

    private fun fileExtension(name: String): String {
        val index = name.lastIndexOf('.')
        if (index <= 0 || index == name.length - 1) {
            return "mp3"
        }
        return name.substring(index + 1)
    }

    private fun sanitizeBaseName(input: String): String {
        val cleaned = input.trim().replace(Regex("[<>:\"/\\\\|?*\\u0000-\\u001F]"), "_")
            .replace(Regex("\\s+"), " ")
            .trim('.', ' ')
        return if (cleaned.isBlank()) {
            "Recording_${System.currentTimeMillis()}"
        } else {
            cleaned
        }
    }
}

enum class RecorderState(val value: String) {
    IDLE("idle"),
    RECORDING("recording"),
    PAUSED("paused"),
    STOPPED("stopped")
}

