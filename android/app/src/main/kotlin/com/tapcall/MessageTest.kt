package com.tapcall

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.telephony.SmsManager
import android.telephony.SmsMessage
import android.telephony.SubscriptionManager
import java.util.UUID
import java.util.concurrent.Executors

/** Manual diagnostic. No contact history, camera inputs, emergency calls or retries. */
class MessageTest : BroadcastReceiver() {
    companion object {
        private val executor = Executors.newSingleThreadExecutor()
        private fun sms(c: Context) = c.getSharedPreferences("camera-test-sms", Context.MODE_PRIVATE)
        private fun mms(c: Context) = c.getSharedPreferences("camera-test-mms", Context.MODE_PRIVATE)
        private fun current(c: Context) = c.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            .getString("flutter.sos", "")

        fun status(c: Context): Map<String, Any> {
            val result = mutableMapOf<String, Any>()
            for ((type, record) in listOf("sms" to sms(c), "mms" to mms(c))) {
                val time = record.getLong("time", 0)
                if (time == 0L) continue
                val state = record.getString("state", "").orEmpty()
                result[type] = if (state == "pending" && System.currentTimeMillis() - time !in 0..120000L)
                    "unknown" else state
                result["time"] = maxOf(time, result["time"] as? Long ?: 0L)
                for (key in listOf("resultCode", "response", "http", "radio")) {
                    if (record.contains(key)) result["$type.$key"] = record.getInt(key, 0)
                }
            }
            return result
        }

        @Synchronized
        fun start(c: Context, number: String, locale: String): Boolean {
            val recent = System.currentTimeMillis() - sms(c).getLong("time", 0)
            if (recent in 0..30000L || "pending" in status(c).values ||
                number != current(c) || !number.matches(Regex("[1-9][0-9]{5,14}")) ||
                !SosSms.permitted(c)) return false
            val id = UUID.randomUUID().toString()
            for (record in listOf(sms(c), mms(c))) {
                record.edit().clear().putString("id", id).putString("state", "pending")
                    .putLong("time", System.currentTimeMillis()).apply()
            }
            val (text, caption) = when (locale) {
                "zh-Hant" -> "短信測試，無需處理。沒有發生跌倒。" to "影片測試，無需處理。這是合成動畫，沒有發生跌倒。"
                "zh" -> "短信测试，无需处理。没有发生摔倒。" to "视频测试，无需处理。这是合成动画，没有发生摔倒。"
                else -> "SMS test only. No action needed. No fall occurred." to
                    "Video test only. Synthetic animation. No fall occurred. No action needed."
            }
            executor.execute {
                try {
                    check(number == current(c))
                    val sim = SubscriptionManager.getDefaultSmsSubscriptionId()
                    check(sim >= 0 && sim != Int.MAX_VALUE)
                    @Suppress("DEPRECATION")
                    val manager = SmsManager.getSmsManagerForSubscriptionId(sim)
                    fun pending(step: String) = PendingIntent.getBroadcast(c, 0,
                        Intent(c, MessageTest::class.java).setData(Uri.parse("tapcall://$step/$id")),
                        PendingIntent.FLAG_ONE_SHOT or PendingIntent.FLAG_MUTABLE)
                    manager.sendTextMessage("+$number", null, text, pending("sent"), pending("report"))
                } catch (_: Exception) {
                    sms(c).edit().putString("state", "failed").apply()
                }
                try {
                    val clip = c.assets.open("message_test.mp4").use { it.readBytes() }
                    check(number == current(c))
                    FallMms.submit(c, number, caption, clip, 3000, test = true)
                } catch (_: Exception) {
                    mms(c).edit().putString("state", "failed").apply()
                }
            }
            return true
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        val record = sms(context)
        if (intent.data?.lastPathSegment != record.getString("id", null)) return
        val edit = record.edit()
        if (intent.data?.host == "sent") {
            edit.putInt("resultCode", resultCode)
            if (intent.hasExtra("errorCode")) edit.putInt("radio", intent.getIntExtra("errorCode", 0))
            if (record.getString("state", "") == "pending") {
                edit.putString("state", if (resultCode == Activity.RESULT_OK) "submitted" else "failed")
            }
        } else if (intent.data?.host == "report" && resultCode == Activity.RESULT_OK) {
            val bytes = intent.getByteArrayExtra("pdu") ?: return
            if (intent.getStringExtra("format") != "3gpp") return
            val report = runCatching { SmsMessage.createFromPdu(bytes, "3gpp") }.getOrNull() ?: return
            if (!report.isStatusReportMessage) return
            if (report.status == 0) edit.putString("state", "delivered")
            if (report.status in 64..127) edit.putString("state", "undelivered")
        }
        edit.apply()
    }
}
