package com.tapcall.two

import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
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
    private val completion = SpeechCompletion()
    private val progress = object : UtteranceProgressListener() {
        override fun onStart(id: String?) = Unit
        override fun onDone(id: String?) = finish(id, true)
        override fun onStop(id: String?, interrupted: Boolean) = finish(id, false)
        @Deprecated("Required for older engines")
        override fun onError(id: String?) = finish(id, false)
        override fun onError(id: String?, errorCode: Int) = finish(id, false)

        private fun finish(id: String?, completed: Boolean) {
            main.post { completion.finish(id, completed) }
        }
    }
    private val waiting = mutableListOf<(Boolean) -> Unit>()

    private var cachedAllVoices = emptyList<Voice>()
    private var cachedOfflineVoices = emptyList<Voice>()
    private var cachedDefaultVoiceName: String? = null
    private var appliedVoiceName: String? = null
    private var appliedLocaleTag: String? = null
    private var appliedPitch = Float.NaN
    private var appliedRate = Float.NaN

    private fun resetEngineState() {
        cachedAllVoices = emptyList()
        cachedOfflineVoices = emptyList()
        cachedDefaultVoiceName = null
        appliedVoiceName = null
        appliedLocaleTag = null
        appliedPitch = Float.NaN
        appliedRate = Float.NaN
    }

    val speaking: Boolean get() = engine?.isSpeaking == true

    fun close() {
        closed = true
        completion.cancel()
        ready = false
        resetEngineState()
        waiting.toList().forEach { it(false) }
        waiting.clear()
        main.removeCallbacksAndMessages(null)
        engine?.shutdown()
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "accessibility" -> activity.startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
            "notificationAccess" -> activity.startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
            "control" -> {
                fun press(accept: Boolean) =
                    CallNotificationService.instance?.pressIncoming(accept) == true ||
                        BoardCallService.instance?.press(accept) == true ||
                        (!accept && CallNotificationService.instance?.pressOngoingHangup() == true)

                result.success(when (call.arguments) {
                    251 -> press(true)
                    252 -> press(false)
                    else -> false
                })
                return
            }
            "volume" -> setVolume(call.arguments as Int)
            "wake" -> wakeScreen()
            "speaking" -> { result.success(speaking); return }
            "stop" -> {
                speechGeneration++
                completion.cancel()
                engine?.stop()
            }
            "voices", "preview", "speak" -> {
                // Keep only the latest announcement if Android is still starting its engine.
                val generation = if (call.method == "voices") speechGeneration else ++speechGeneration
                withEngine { justInitialized ->
                    if (call.method == "voices" || generation == speechGeneration) speech(call, result, justInitialized)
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

    private var engineGeneration = 0L

    private fun withEngine(action: (Boolean) -> Unit) {
        if (ready) {
            action(false)
            return
        }
        waiting.add(action)
        main.postDelayed({
            if (waiting.remove(action)) {
                if (!ready && waiting.isEmpty()) {
                    engineGeneration++
                    engine?.shutdown()
                    engine = null
                }
                action(false)
            }
        }, 5000)
        if (engine != null) return
        resetEngineState()
        val generation = ++engineGeneration
        engine = TextToSpeech(activity.applicationContext) { status ->
            // On a phone without a speech engine, Android may call back inside the constructor.
            main.post {
                if (closed || generation != engineGeneration) return@post
                ready = status == TextToSpeech.SUCCESS
                if (ready) {
                    engine?.setOnUtteranceProgressListener(progress)
                    refreshVoices()
                }
                val pending = waiting.toList()
                waiting.clear()
                pending.forEach { it(ready) }
                if (!ready) {
                    engine?.shutdown()
                    engine = null
                }
            }
        }
    }

    private fun refreshVoices() {
        cachedAllVoices = engine?.voices.orEmpty().toList()
        cachedOfflineVoices = cachedAllVoices.filter {
            !it.isNetworkConnectionRequired && "notInstalled" !in it.features.orEmpty()
        }.sortedBy { it.name }
        cachedDefaultVoiceName = engine?.defaultVoice?.name
    }

    private fun applyVoice(voice: Voice): Boolean {
        if (appliedVoiceName == voice.name) return true
        if (engine?.setVoice(voice) != TextToSpeech.SUCCESS) return false
        appliedVoiceName = voice.name
        appliedLocaleTag = null
        return true
    }

    private fun applyLanguage(locale: Locale): Boolean {
        val tag = locale.toLanguageTag()
        if (appliedLocaleTag == tag) return true
        val status = engine?.setLanguage(locale) ?: return false
        if (status < TextToSpeech.LANG_AVAILABLE) return false
        appliedLocaleTag = tag
        appliedVoiceName = null
        return true
    }

    private fun languageRank(locale: Locale, tag: String?): Int {
        val lang = locale.language.lowercase(Locale.ROOT)
        val region = locale.country.uppercase(Locale.ROOT)
        return when (tag) {
            "zh-HK" -> if (lang == "yue" || lang == "zh" && region == "HK") 0 else 2
            "zh-CN" -> if (lang == "cmn" && region !in setOf("HK", "TW") || lang == "zh" && region == "CN") 0 else 2
            "en-US", "en" -> if (lang != "en") 2 else if (region == "US") 0 else 1
            else -> 2
        }
    }

    private fun speech(call: MethodCall, result: MethodChannel.Result, justInitialized: Boolean) {
        val tts = engine
        if (ready && !justInitialized && (call.method == "voices" || cachedAllVoices.isEmpty())) refreshVoices()
        val offline = cachedOfflineVoices
        if (call.method == "voices") {
            result.success(offline.associate { it.name to "${it.locale.displayName} · ${it.name}" })
            return
        }
        val name = call.argument<String>("voice")
        val tag = call.argument<String>("language")
        val forceLanguage = call.argument<Boolean>("forceLanguage") == true
        val saved = offline.find { it.name == name }
        val matchingOffline = offline.filter { languageRank(it.locale, tag) < 2 }
            .minByOrNull { languageRank(it.locale, tag) }
        val matchingAny = if (matchingOffline != null) null else cachedAllVoices.filter {
            "notInstalled" !in it.features.orEmpty() && languageRank(it.locale, tag) < 2
        }.minByOrNull { languageRank(it.locale, tag) }
        val voice = when {
            saved != null && (!forceLanguage || languageRank(saved.locale, tag) == 0) -> saved
            tag != null && matchingOffline != null -> matchingOffline
            tag != null && matchingAny != null -> matchingAny
            !name.isNullOrBlank() && saved == null -> null
            else -> null
        }
        val fallbacks = when (tag) {
            "zh-HK" -> listOf(Locale.forLanguageTag("yue-HK"), Locale.forLanguageTag("zh-HK"))
            "zh-CN" -> listOf(Locale.SIMPLIFIED_CHINESE)
            "en-US", "en" -> listOf(Locale.US)
            else -> emptyList()
        }
        var locale = if (voice != null && applyVoice(voice)) {
            voice.locale
        } else {
            fallbacks.firstOrNull { candidate ->
                applyLanguage(candidate)
            }
        }
        if (locale == null && (name.isNullOrBlank() || forceLanguage)) {
            val safeFallback = saved
                ?: offline.find { it.name == cachedDefaultVoiceName }
                ?: offline.find { it.locale == Locale.getDefault() }
                ?: offline.find { it.locale.language == Locale.getDefault().language }
                ?: offline.firstOrNull()
            if (safeFallback != null && applyVoice(safeFallback)) {
                locale = safeFallback.locale
            }
        }
        if (!ready || tts == null || locale == null) {
            result.error("voice", "Offline voice unavailable", null)
            return
        }
        val language = when (locale.language) {
            "cmn" -> 2
            "yue" -> 1
            "zh" -> if (locale.script == "Hant" || locale.country in setOf("HK", "TW", "MO")) 1 else 2
            else -> 0
        }
        val text = if (call.argument<Boolean>("clock") == true) {
            DateFormat.getDateTimeInstance(DateFormat.FULL, DateFormat.SHORT, locale).format(Date())
        } else {
            call.argument<List<String>>("translations")?.getOrNull(language)
                ?: call.argument<String>("text")
                ?: listOf("Hello, this is your selected voice.", "你好，這是語音試聽。", "你好，这是语音试听。")[language]
        }
        val pitch = call.argument<Number>("pitch")?.toFloat()?.coerceIn(0.5f, 1.6f) ?: 1.0f
        if (pitch != appliedPitch && tts.setPitch(pitch) == TextToSpeech.SUCCESS) appliedPitch = pitch
        val rate = call.argument<Number>("rate")?.toFloat()?.coerceIn(0.5f, 1.5f) ?: 1.0f
        if (rate != appliedRate && tts.setSpeechRate(rate) == TextToSpeech.SUCCESS) appliedRate = rate
        val id = "tapcall-$speechGeneration"
        if (tts.speak(text, TextToSpeech.QUEUE_FLUSH, null, id) != TextToSpeech.SUCCESS) {
            result.error("voice", "Speech unavailable", null)
            return
        }
        completion.cancel()
        if (call.argument<Boolean>("waitForCompletion") == true) {
            completion.track(id) { result.success(it) }
        } else {
            result.success(true)
        }
    }
}
