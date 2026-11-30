package com.tapcall.two

import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.speech.tts.TextToSpeech
import android.speech.tts.Voice
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.text.DateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.roundToInt

class DeviceTools(private val activity: MainActivity) {
    private val main = Handler(Looper.getMainLooper())
    private var ready = false
    private var closed = false
    private var engine: TextToSpeech? = null
    private var speechGeneration = 0
    private val waiting = mutableListOf<() -> Unit>()

    val speaking: Boolean get() = engine?.isSpeaking == true

    fun close() {
        closed = true
        waiting.clear()
        main.removeCallbacksAndMessages(null)
        engine?.shutdown()
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "accessibility" -> activity.startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
            "control" -> {
                result.success(BoardCallService.instance?.press(call.arguments == 251) ?: false)
                return
            }
            "volume" -> setVolume(call.arguments as Int)
            "wake" -> wakeScreen()
            "stop" -> {
                speechGeneration++
                engine?.stop()
            }
            "voices", "preview", "speak" -> {
                // Keep only the latest announcement if Android is still starting its engine.
                val generation = if (call.method == "voices") speechGeneration else ++speechGeneration
                withEngine {
                    if (call.method == "voices" || generation == speechGeneration) speech(call, result)
                    else result.success(false)
                }
                return
            }
            else -> {
                result.notImplemented()
                return
            }
        }
        result.success(null)
    }

    private fun setVolume(percent: Int) {
        val audio = activity.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val stream = if (audio.mode == AudioManager.MODE_IN_COMMUNICATION) {
            AudioManager.STREAM_VOICE_CALL
        } else AudioManager.STREAM_MUSIC
        val level = (percent.coerceIn(0, 100) * audio.getStreamMaxVolume(stream) / 100.0).roundToInt()
        audio.setStreamVolume(stream, level, 0)
    }

    @Suppress("DEPRECATION")
    private fun wakeScreen() {
        val power = activity.getSystemService(Context.POWER_SERVICE) as PowerManager
        if (power.isInteractive) return
        val flags = PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP
        power.newWakeLock(flags, "TapCall:motion").acquire(3000)
    }

    private fun withEngine(action: () -> Unit) {
        if (ready) {
            action()
            return
        }
        waiting.add(action)
        if (engine != null) return
        engine = TextToSpeech(activity.applicationContext) { status ->
            // On a phone without a speech engine, Android may call back inside the constructor.
            main.post {
                if (closed) return@post
                ready = status == TextToSpeech.SUCCESS
                val pending = waiting.toList()
                waiting.clear()
                pending.forEach { it() }
                if (!ready) {
                    engine?.shutdown()
                    engine = null
                }
            }
        }
    }

    private fun offlineVoices(tts: TextToSpeech?): List<Voice> =
        if (ready) tts?.voices.orEmpty().filter {
            !it.isNetworkConnectionRequired && "notInstalled" !in it.features.orEmpty()
        }.sortedBy { it.name } else emptyList()

    private fun speech(call: MethodCall, result: MethodChannel.Result) {
        val tts = engine
        val offline = offlineVoices(tts)
        if (call.method == "voices") {
            result.success(offline.associate { it.name to "${it.locale.displayName} · ${it.name}" })
            return
        }
        val name = call.argument<String>("voice")
        val voice = if (name.isNullOrBlank()) {
            offline.find { it.name == tts?.defaultVoice?.name }
                ?: offline.find { it.locale == Locale.getDefault() }
                ?: offline.find { it.locale.language == Locale.getDefault().language }
                ?: offline.firstOrNull()
        } else offline.find { it.name == name }
        if (tts == null || voice == null || tts.setVoice(voice) != TextToSpeech.SUCCESS) {
            result.error("voice", "Offline voice unavailable", null)
            return
        }
        val locale = voice.locale
        val language = when (locale.language) {
            "yue" -> 1
            "zh" -> if (locale.script == "Hant" || locale.country in setOf("HK", "TW", "MO")) 1 else 2
            else -> 0
        }
        val text = if (call.argument<Boolean>("clock") == true) {
            DateFormat.getDateTimeInstance(DateFormat.FULL, DateFormat.SHORT, locale).format(Date())
        } else {
            call.argument<List<String>>("translations")?.getOrNull(language)
                ?: call.argument<String>("text")
                ?: listOf("Hello, this is your TapCall voice.", "你好，這是語音試聽。", "你好，这是语音试听。")[language]
        }
        if (tts.speak(text, TextToSpeech.QUEUE_FLUSH, null, "tapcall") == TextToSpeech.SUCCESS) {
            result.success(true)
        } else result.error("voice", "Speech unavailable", null)
    }
}
