package com.example.audio_recorder

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "dk_audio_recorder/methods"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                try {
                    handleMethodCall(call, result)
                } catch (e: Exception) {
                    result.error("native_error", e.message, null)
                }
            }
    }

    private fun handleMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getState" -> {
                result.success(
                    mapOf(
                        "state" to RecorderManager.getState().value,
                        "elapsedMs" to RecorderManager.getElapsedMs()
                    )
                )
            }

            "startRecording" -> {
                val sampleRate = call.argument<Int>("sampleRate") ?: 44100
                val bitrate = call.argument<Int>("bitrate") ?: 128000
                RecorderManager.startRecording(applicationContext, sampleRate, bitrate)
                result.success(null)
            }

            "pauseRecording" -> {
                RecorderManager.pauseRecording(applicationContext)
                result.success(null)
            }

            "resumeRecording" -> {
                RecorderManager.resumeRecording(applicationContext)
                result.success(null)
            }

            "prepareStop" -> {
                result.success(RecorderManager.prepareStop(applicationContext))
            }

            "finalizeStop" -> {
                result.success(RecorderManager.finalizeStop(applicationContext))
            }

            "discardCurrent" -> {
                RecorderManager.discardCurrent(applicationContext)
                result.success(null)
            }

            "cleanupFile" -> {
                val path = call.argument<String>("path") ?: throw IllegalArgumentException("path is required")
                RecorderManager.cleanupFile(path)
                result.success(null)
            }

            "saveFileToMediaStore" -> {
                val sourcePath = call.argument<String>("sourcePath")
                    ?: throw IllegalArgumentException("sourcePath is required")
                val desiredBaseName = call.argument<String>("desiredBaseName")
                    ?: throw IllegalArgumentException("desiredBaseName is required")
                val extension = call.argument<String>("extension")
                    ?: throw IllegalArgumentException("extension is required")
                val mimeType = call.argument<String>("mimeType")
                    ?: throw IllegalArgumentException("mimeType is required")

                val response = RecorderManager.saveToMediaStore(
                    applicationContext,
                    sourcePath,
                    desiredBaseName,
                    extension,
                    mimeType
                )
                result.success(response)
            }

            "listRecordings" -> {
                result.success(RecorderManager.listRecordings(applicationContext))
            }

            "renameRecording" -> {
                val id = call.argument<Number>("id")?.toLong()
                    ?: throw IllegalArgumentException("id is required")
                val desiredBaseName = call.argument<String>("desiredBaseName")
                    ?: throw IllegalArgumentException("desiredBaseName is required")

                RecorderManager.renameRecording(applicationContext, id, desiredBaseName)
                result.success(null)
            }

            "deleteRecordings" -> {
                val rawIds = call.argument<List<Number>>("ids") ?: emptyList()
                val ids = rawIds.map { it.toLong() }
                RecorderManager.deleteRecordings(applicationContext, ids)
                result.success(null)
            }

            else -> result.notImplemented()
        }
    }
}

