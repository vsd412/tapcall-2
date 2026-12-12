package com.tapcall.two

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.ToneGenerator
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import io.flutter.plugin.common.MethodCall
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale
import java.util.UUID

internal object WatchCompanion {
    const val CHANNEL = "tapcall_watch_alerts"
    const val OK = "com.tapcall.two.ACTION_CHECK_IN_OK"
    const val FIND = "com.tapcall.two.ACTION_FIND_PHONE"
    const val SOS = "com.tapcall.two.ACTION_WATCH_SOS"
    private const val PING = 7101
    private const val CARD = 7102
    var onEvent: (() -> Unit)? = null

    private fun journal(c: Context) = c.getSharedPreferences("watch_companion", Context.MODE_PRIVATE)
    // SharedPreferences.getInstance() uses the legacy Flutter Android preferences file.
    private fun allowed(c: Context, action: String): Boolean {
        val p = c.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        return p.getBoolean("flutter.watch.enabled", false) && when (action) {
            OK -> true
            FIND -> p.getBoolean("flutter.watch.allowFindPhone", true)
            SOS -> p.getBoolean("flutter.watch.allowWatchSos", false)
            else -> false
        }
    }

    private fun manager(c: Context) = c.getSystemService(NotificationManager::class.java)
    fun available(c: Context): Boolean {
        val manager = manager(c)
        return (Build.VERSION.SDK_INT < 24 || manager.areNotificationsEnabled()) &&
            (Build.VERSION.SDK_INT < 26 || manager.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE)
    }

    @Suppress("DEPRECATION")
    fun post(c: Context, call: MethodCall, quick: Boolean): Boolean {
        if (!allowed(c, OK)) return false
        val manager = manager(c)
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel(CHANNEL, "TapCall watch alerts", NotificationManager.IMPORTANCE_HIGH))
            Notification.Builder(c, CHANNEL)
        } else Notification.Builder(c).setPriority(Notification.PRIORITY_HIGH)
        if (!available(c)) return false
        val id = if (quick) CARD else PING
        builder.setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle(call.argument<String>("title"))
            .setContentText(call.argument<String>("body"))
            .setOngoing(quick)
        fun button(action: String, label: String) {
            if (!allowed(c, action)) return
            val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            val intent = Intent(c, if (action == SOS) MainActivity::class.java else WatchActionReceiver::class.java)
                .setAction(action).putExtra("watchCard", id)
            val tap = if (action == SOS) {
                // Android 12+ disallows starting activities from notification trampoline receivers.
                val token = UUID.randomUUID().toString()
                journal(c).edit().putString("sosToken", token).apply()
                intent.putExtra("watchToken", token)
                PendingIntent.getActivity(c, id, intent, flags)
            } else PendingIntent.getBroadcast(c, id, intent, flags)
            builder.addAction(Notification.Action.Builder(null, call.argument<String>(label), tap).build())
        }
        button(OK, "ok")
        button(if (quick) FIND else SOS, if (quick) "find" else "sos")
        manager.notify(id, builder.build())
        return true
    }

    fun clear(c: Context) {
        manager(c).cancel(PING)
        manager(c).cancel(CARD)
        journal(c).edit().remove("sosToken").apply()
    }

    fun receiveSos(c: Context, intent: Intent?) {
        if (intent?.action != SOS || !allowed(c, SOS)) return
        val token = journal(c).getString("sosToken", null) ?: return
        if (token != intent.getStringExtra("watchToken")) return
        journal(c).edit().remove("sosToken").apply()
        record(c, "sos")
        manager(c).cancel(PING)
    }

    fun receive(c: Context, intent: Intent): Boolean {
        val action = intent.action ?: return false
        if (!allowed(c, action)) return false
        when (action) {
            OK -> {
                record(c, "ok")
                val id = intent.getIntExtra("watchCard", 0)
                if (id == PING || id == CARD) manager(c).cancel(id)
                if (id == PING) journal(c).edit().remove("sosToken").apply()
            }
            FIND -> record(c, "find")
        }
        return action == FIND
    }

    private fun readEvents(c: Context): JSONArray =
        runCatching { JSONArray(journal(c).getString("events", "[]")) }.getOrElse { JSONArray() }

    private fun record(c: Context, action: String) {
        val prefs = journal(c)
        val events = readEvents(c)
        if (events.length() >= 30) events.remove(0)
        events.put(JSONObject().put("action", action).put("time", System.currentTimeMillis())
            .put("id", UUID.randomUUID().toString()))
        prefs.edit().putString("events", events.toString()).apply()
        onEvent?.invoke()
    }

    // With retained delivery Flutter acknowledges IDs after persisting its history.
    fun drain(c: Context, call: MethodCall): List<Map<String, Any>> {
        val prefs = journal(c)
        val events = readEvents(c)
        val acknowledged = call.argument<List<String>>("ack").orEmpty().toSet()
        val remaining = JSONArray()
        val result = buildList {
            for (i in 0 until events.length()) {
                val e = events.optJSONObject(i) ?: continue
                val id = e.optString("id")
                val action = e.optString("action")
                val time = e.optLong("time", -1L)
                if (id.isEmpty() || action.isEmpty() || time < 0L || id in acknowledged) continue
                remaining.put(e)
                add(mapOf("id" to id, "action" to action, "time" to time))
            }
        }
        prefs.edit().putString("events", if (call.argument<Boolean>("retain") == true) remaining.toString() else "[]").apply()
        return result
    }

    internal fun findPhonePrompt(languagePref: Int, systemLocale: Locale = Locale.getDefault()): Pair<Locale, String> {
        val resolved = when (languagePref) {
            1 -> "en"
            2 -> "zh-Hant"
            3 -> "zh-Hans"
            else -> when {
                systemLocale.language != "zh" -> "en"
                systemLocale.script == "Hant" || systemLocale.country in setOf("HK", "MO", "TW") -> "zh-Hant"
                else -> "zh-Hans"
            }
        }
        return when (resolved) {
            "zh-Hant" -> Locale.forLanguageTag("zh-HK") to "TapCall 電話喺呢度！"
            "zh-Hans" -> Locale.SIMPLIFIED_CHINESE to "TapCall 手机在这里！"
            else -> Locale.ENGLISH to "TapCall phone is right here!"
        }
    }

    internal fun readLanguagePref(c: Context): Int {
        val p = c.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        return runCatching { p.getLong("flutter.language", 0L).toInt() }
            .recoverCatching { p.getInt("flutter.language", 0) }
            .getOrDefault(0)
    }
}

class WatchActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (!WatchCompanion.receive(context, intent)) return
        val pending = goAsync()
        val main = Handler(Looper.getMainLooper())
        val chime = runCatching { ToneGenerator(AudioManager.STREAM_ALARM, 95) }
            .recoverCatching { ToneGenerator(AudioManager.STREAM_MUSIC, 95) }
            .getOrNull()
        chime?.startTone(ToneGenerator.TONE_PROP_ACK, 550)
        val (targetLocale, prompt) = WatchCompanion.findPhonePrompt(WatchCompanion.readLanguagePref(context))
        var engine: TextToSpeech? = null
        var finished = false
        val finish = Runnable {
            if (!finished) {
                finished = true
                chime?.release()
                engine?.shutdown()
                pending.finish()
            }
        }
        main.postDelayed(finish, 8000)
        engine = TextToSpeech(context.applicationContext) { status ->
            main.post {
                val tts = engine
                if (finished || status != TextToSpeech.SUCCESS || tts == null) return@post
                tts.setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_ALARM)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build()
                )
                val availability = tts.setLanguage(targetLocale)
                if (availability == TextToSpeech.LANG_MISSING_DATA || availability == TextToSpeech.LANG_NOT_SUPPORTED) {
                    if (targetLocale.language == "zh") {
                        tts.setLanguage(Locale.SIMPLIFIED_CHINESE)
                    } else {
                        tts.setLanguage(Locale.ENGLISH)
                    }
                }
                tts.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                    override fun onStart(id: String?) {}
                    override fun onDone(id: String?) { main.post(finish) }
                    @Deprecated("Android callback")
                    override fun onError(id: String?) { main.postDelayed(finish, 500) }
                })
                tts.speak(prompt, TextToSpeech.QUEUE_FLUSH, null, "watch-find")
            }
        }
    }
}
