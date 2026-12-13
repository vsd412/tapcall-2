package com.tapcall.two

import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.plugin.common.MethodChannel

/** One foreground utterance. Each listener belongs to exactly one request. */
class VoiceInput(private val context: Context) {
    private val handler = Handler(Looper.getMainLooper())
    private var active: SpeechRecognizer? = null
    private var pending: MethodChannel.Result? = null
    private val deadline = Runnable { finish(null, "no_match") }

    fun status() = mapOf(
        "available" to SpeechRecognizer.isRecognitionAvailable(context),
        "onDeviceAvailable" to (android.os.Build.VERSION.SDK_INT >= 31 && SpeechRecognizer.isOnDeviceRecognitionAvailable(context))
    )

    fun listen(language: String, reply: MethodChannel.Result, extended: Boolean = false, speed: String = "balanced") {
        finish(null)
        pending = reply
        try {
            val network = context.getSystemService(ConnectivityManager::class.java)
            val offline = network.getNetworkCapabilities(network.activeNetwork)
                ?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) != true
            val recognizer = if (offline && Build.VERSION.SDK_INT >= 31 &&
                SpeechRecognizer.isOnDeviceRecognitionAvailable(context)) {
                SpeechRecognizer.createOnDeviceSpeechRecognizer(context)
            } else if (SpeechRecognizer.isRecognitionAvailable(context)) {
                SpeechRecognizer.createSpeechRecognizer(context)
            } else {
                finish(null, "unavailable")
                return
            }
            active = recognizer
            recognizer.setRecognitionListener(object : RecognitionListener {
                override fun onResults(results: Bundle?) {
                    if (active === recognizer) finish(results
                        ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.map { it.trim() }?.filter { it.isNotEmpty() }?.take(5), "no_match")
                }
                override fun onError(error: Int) { if (active === recognizer) finish(null, when (error) {
                    SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "permission"
                    SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT, SpeechRecognizer.ERROR_SERVER, SpeechRecognizer.ERROR_SERVER_DISCONNECTED -> "network"
                    SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "no_match"
                    SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED, SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE -> "language_unavailable"
                    SpeechRecognizer.ERROR_AUDIO -> "audio"
                    SpeechRecognizer.ERROR_RECOGNIZER_BUSY, SpeechRecognizer.ERROR_TOO_MANY_REQUESTS -> "busy"
                    else -> "client"
                }) }
                override fun onReadyForSpeech(params: Bundle?) {}
                override fun onBeginningOfSpeech() {}
                override fun onRmsChanged(rmsdB: Float) {}
                override fun onBufferReceived(buffer: ByteArray?) {}
                override fun onEndOfSpeech() {}
                override fun onPartialResults(partialResults: Bundle?) {}
                override fun onEvent(eventType: Int, params: Bundle?) {}
            })
            handler.postDelayed(deadline, if (extended) 25000 else 20000)
            val (minimum, complete, possible) = when (speed) {
                "fast" -> if (extended) Triple(1800L, 1200L, 900L) else Triple(800L, 550L, 450L)
                "patient" -> if (extended) Triple(4500L, 3400L, 2600L) else Triple(1800L, 1500L, 1200L)
                else -> if (extended) Triple(3000L, 2200L, 1800L) else Triple(1200L, 900L, 700L)
            }
            recognizer.startListening(Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                if (offline) putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, language)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, language)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 5)
                putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_MINIMUM_LENGTH_MILLIS, minimum)
                putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, complete)
                putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_POSSIBLY_COMPLETE_SILENCE_LENGTH_MILLIS, possible)
            })
        } catch (_: SecurityException) {
            finish(null, "permission")
        } catch (_: RuntimeException) {
            finish(null)
        }
    }

    fun finish(candidates: List<String>?, error: String = "client") {
        handler.removeCallbacks(deadline)
        val recognizer = active
        active = null
        val result = pending
        pending = null
        try {
            recognizer?.destroy()
        } finally {
            val recognized = candidates?.firstOrNull()
            result?.success(mapOf("text" to recognized, "candidates" to candidates.orEmpty(), "error" to if (recognized == null) error else null))
        }
    }
}
