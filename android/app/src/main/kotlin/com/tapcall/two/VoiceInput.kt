package com.tapcall.two

import android.content.Context
import android.content.Intent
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
    private val deadline = Runnable { finish(null) }

    fun listen(language: String, reply: MethodChannel.Result) {
        finish(null)
        pending = reply
        try {
            if (!SpeechRecognizer.isRecognitionAvailable(context)) {
                finish(null)
                return
            }
            val recognizer = SpeechRecognizer.createSpeechRecognizer(context)
            active = recognizer
            recognizer.setRecognitionListener(object : RecognitionListener {
                override fun onResults(results: Bundle?) {
                    if (active === recognizer) finish(results
                        ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull())
                }
                override fun onError(error: Int) { if (active === recognizer) finish(null) }
                override fun onReadyForSpeech(params: Bundle?) {}
                override fun onBeginningOfSpeech() {}
                override fun onRmsChanged(rmsdB: Float) {}
                override fun onBufferReceived(buffer: ByteArray?) {}
                override fun onEndOfSpeech() {}
                override fun onPartialResults(partialResults: Bundle?) {}
                override fun onEvent(eventType: Int, params: Bundle?) {}
            })
            handler.postDelayed(deadline, 20000)
            recognizer.startListening(Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, language)
            })
        } catch (_: RuntimeException) {
            finish(null)
        }
    }

    fun finish(text: String?) {
        handler.removeCallbacks(deadline)
        val recognizer = active
        active = null
        recognizer?.destroy()
        pending?.success(text)
        pending = null
    }
}
