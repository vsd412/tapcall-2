package com.tapcall.two

import android.app.Activity
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.plugin.common.MethodChannel

/** One offline utterance, armed only during an opted-in alert. */
class FallVoice(private val activity: Activity, private val speaking: () -> Boolean) {
    private val handler = Handler(Looper.getMainLooper())
    private var recognizer: SpeechRecognizer? = null
    private var reply: MethodChannel.Result? = null
    fun available() = Build.VERSION.SDK_INT >= 31 && SpeechRecognizer.isOnDeviceRecognitionAvailable(activity)
    fun end(cancel: Boolean = false) {
        handler.removeCallbacksAndMessages(null)
        val result = reply
        reply = null
        recognizer?.destroy()
        recognizer = null
        result?.success(cancel)
    }

    fun listen(language: String, result: MethodChannel.Result) {
        end()
        if (Build.VERSION.SDK_INT < 31 || !available()) { result.success(false); return }
        reply = result
        fun afterPrompt() {
            if (speaking()) { handler.postDelayed({ afterPrompt() }, 150); return }
            try {
                val engine = SpeechRecognizer.createOnDeviceSpeechRecognizer(activity)
                recognizer = engine
                engine.setRecognitionListener(object : RecognitionListener {
                    override fun onResults(data: Bundle?) {
                        if (recognizer !== engine) return
                        val phrase = data?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                            ?.firstOrNull()?.lowercase()?.replace(Regex("[\\s'’.,!。！]"), "")
                        end(phrase in setOf("imok","imokay","iamok","iamokay","我沒事","我没事"))
                    }
                    override fun onError(error: Int) { if (recognizer === engine) end() }
                    override fun onReadyForSpeech(params: Bundle?) {}
                    override fun onBeginningOfSpeech() {}
                    override fun onRmsChanged(rmsdB: Float) {}
                    override fun onBufferReceived(buffer: ByteArray?) {}
                    override fun onEndOfSpeech() {}
                    override fun onPartialResults(data: Bundle?) {}
                    override fun onEvent(type: Int, params: Bundle?) {}
                })
                engine.startListening(Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE, language)
                })
            } catch (_: RuntimeException) { end() }
        }
        handler.postDelayed({ afterPrompt() }, 300)
    }
}
