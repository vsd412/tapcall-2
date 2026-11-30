package com.tapcall.two

import android.Manifest
import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Handler
import android.os.SystemClock
import android.util.Log
import android.net.Uri
import android.telephony.SmsManager
import android.telephony.SubscriptionManager
import java.util.UUID
import java.util.concurrent.Executors

// Accessed on the main looper, including carrier callbacks. Match failures to
// the attempt so a late multipart broadcast cannot unlock a newer submission.
internal class SmsCooldown {
    private data class Attempt(val id: String, var submittedAt: Long? = null)
    private val recent = mutableMapOf<String, Attempt>()

    fun reserve(number: String, id: String, now: Long): Boolean {
        recent.entries.removeAll { it.value.submittedAt?.let { sent -> now - sent >= 30_000 } == true }
        if (number in recent) return false
        recent[number] = Attempt(id)
        return true
    }

    fun submitted(number: String, id: String, now: Long) {
        recent[number]?.takeIf { it.id == id }?.submittedAt = now
    }

    fun failed(id: String) { recent.entries.removeAll { it.value.id == id } }
}

// A send result is a carrier submission result. It cannot confirm the person read the message.
class SosSms : BroadcastReceiver() {
    companion object {
        private val cooldown = SmsCooldown()
        private val worker = Executors.newSingleThreadExecutor()
        private fun state(context: Context) = context.getSharedPreferences("sos-sms", Context.MODE_PRIVATE)
        fun status(context: Context) = state(context).getString("status", "")
        fun permitted(context: Context) =
            context.checkSelfPermission(Manifest.permission.SEND_SMS) == PackageManager.PERMISSION_GRANTED

        fun submit(context: Context, number: String, message: String, complete: (Boolean) -> Unit) {
            val id = UUID.randomUUID().toString()
            if (!cooldown.reserve(number, id, SystemClock.elapsedRealtime())) {
                complete(true)
                return
            }
            val main = Handler(context.mainLooper)
            val record = state(context)
            record.edit().putString("id", id).putString("status", "pending").apply()
            worker.execute {
                try {
                    require(number.matches(Regex("[1-9][0-9]{5,14}")) && message.isNotBlank() && message.length <= 500)
                    check(permitted(context))
                    val sim = SubscriptionManager.getDefaultSmsSubscriptionId()
                    check(sim >= 0 && sim != Int.MAX_VALUE)
                    @Suppress("DEPRECATION")
                    val manager = SmsManager.getSmsManagerForSubscriptionId(sim)
                    val parts = manager.divideMessage(message)
                    val callbacks = ArrayList(parts.indices.map { index ->
                        val intent = Intent(context, SosSms::class.java)
                            .setData(Uri.parse("tapcall://sms/$id/$index"))
                            .putExtra("id", id).putExtra("parts", parts.size)
                        PendingIntent.getBroadcast(context, 0, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_ONE_SHOT)
                    })
                    if (parts.size == 1) manager.sendTextMessage("+$number", null, parts.first(), callbacks.first(), null)
                    else manager.sendMultipartTextMessage("+$number", null, parts, callbacks, null)
                    main.post {
                        cooldown.submitted(number, id, SystemClock.elapsedRealtime())
                        complete(true)
                    }
                } catch (e: RuntimeException) {
                    Log.d("TapCallSms", "submission failed type=${e.javaClass.simpleName}")
                    main.post {
                        cooldown.failed(id)
                        complete(false)
                        if (record.getString("id", null) == id) record.edit().putString("status", "failed").apply()
                    }
                }
            }
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getStringExtra("id") ?: return
        if (resultCode != Activity.RESULT_OK) {
            cooldown.failed(id)
            Log.d("TapCallSms", "carrier rejected submission code=$resultCode")
        }
        val record = state(context)
        if (intent.getStringExtra("id") != record.getString("id", null) || status(context) != "pending") return
        val count = intent.getIntExtra("parts", 1)
        val index = intent.data?.lastPathSegment ?: return
        val received = if (record.getString("progressId", null) == id) record.getStringSet("parts", emptySet()).orEmpty() else emptySet()
        val parts = received + index
        val outcome = when {
            resultCode != Activity.RESULT_OK -> "failed"
            parts.size == count -> "submitted"
            else -> "pending"
        }
        record.edit().putString("progressId", id).putStringSet("parts", parts).putString("status", outcome).apply()
    }
}
