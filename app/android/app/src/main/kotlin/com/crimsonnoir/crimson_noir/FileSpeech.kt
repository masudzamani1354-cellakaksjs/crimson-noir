package com.crimsonnoir.crimson_noir

import android.content.Context
import android.content.Intent
import android.media.AudioFormat
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Pronunciation lab: recognises an already-recorded 16 kHz mono WAV with the phone's own speech recognizer, so the
 * SAME take is both measured (pitch, lengths) and transcribed. Needs Android 13+ (RecognizerIntent.EXTRA_AUDIO_SOURCE);
 * older phones answer "unsupported" and the Dart side asks for a second, live take instead (said in the UI).
 */
object FileSpeech {
    private var recognizer: SpeechRecognizer? = null

    /** PCM bytes of the WAV's data chunk (16-bit little endian). */
    private fun pcmOf(wav: ByteArray): ByteArray {
        if (wav.size < 12 || String(wav, 0, 4) != "RIFF") return wav
        var pos = 12
        val bb = ByteBuffer.wrap(wav).order(ByteOrder.LITTLE_ENDIAN)
        while (pos + 8 <= wav.size) {
            val id = String(wav, pos, 4)
            val len = bb.getInt(pos + 4)
            if (id == "data") return wav.copyOfRange(pos + 8, minOf(wav.size, pos + 8 + len))
            pos += 8 + len + (len and 1)
        }
        return ByteArray(0)
    }

    fun recognize(ctx: Context, path: String, lang: String, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 33) {
            result.success(mapOf("status" to "unsupported"))
            return
        }
        if (!SpeechRecognizer.isRecognitionAvailable(ctx)) {
            result.success(mapOf("status" to "unavailable"))
            return
        }
        val pcm = try { pcmOf(File(path).readBytes()) } catch (e: Exception) { ByteArray(0) }
        if (pcm.isEmpty()) {
            result.success(mapOf("status" to "error", "error" to "empty"))
            return
        }
        val pipe = ParcelFileDescriptor.createPipe()
        Thread {
            try {
                FileOutputStream(pipe[1].fileDescriptor).use { it.write(pcm) }
            } catch (_: Exception) {
            } finally {
                try { pipe[1].close() } catch (_: Exception) {}
            }
        }.start()
        val main = Handler(Looper.getMainLooper())
        main.post {
            var done = false
            fun finish(m: Map<String, Any?>) {
                if (done) return
                done = true
                try { recognizer?.destroy() } catch (_: Exception) {}
                recognizer = null
                try { pipe[0].close() } catch (_: Exception) {}
                result.success(m)
            }
            val onDevice = SpeechRecognizer.isOnDeviceRecognitionAvailable(ctx)
            val sr = if (onDevice) SpeechRecognizer.createOnDeviceSpeechRecognizer(ctx) else SpeechRecognizer.createSpeechRecognizer(ctx)
            recognizer = sr
            sr.setRecognitionListener(object : RecognitionListener {
                override fun onResults(b: Bundle?) {
                    val list = b?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                    finish(mapOf("status" to "text", "text" to (list?.firstOrNull() ?: ""), "onDevice" to onDevice))
                }
                override fun onError(error: Int) {
                    val name = when (error) {
                        SpeechRecognizer.ERROR_NO_MATCH -> "no_match"
                        SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED -> "language_not_supported"
                        SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE -> "language_unavailable"
                        SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> "network"
                        SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "permission"
                        else -> "error_$error"
                    }
                    finish(mapOf("status" to if (name.startsWith("language")) "unavailable" else "error", "error" to name))
                }
                override fun onReadyForSpeech(p: Bundle?) {}
                override fun onBeginningOfSpeech() {}
                override fun onRmsChanged(v: Float) {}
                override fun onBufferReceived(b: ByteArray?) {}
                override fun onEndOfSpeech() {}
                override fun onPartialResults(b: Bundle?) {}
                override fun onEvent(t: Int, b: Bundle?) {}
            })
            val i = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, lang)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE, pipe[0])
                putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_ENCODING, AudioFormat.ENCODING_PCM_16BIT)
                putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_SAMPLING_RATE, 16000)
                putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_CHANNEL_COUNT, 1)
            }
            sr.startListening(i)
            main.postDelayed({ finish(mapOf("status" to "error", "error" to "timeout")) }, 20000)
        }
    }
}
