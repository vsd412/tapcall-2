package com.tapcall.two

import android.Manifest
import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Handler
import android.util.Log
import android.net.Uri
import android.telephony.SmsManager
import android.telephony.SubscriptionManager
import java.util.UUID
import java.util.concurrent.Executors

// A send result is a carrier submission result. It cannot confirm the person read the message.
class SosSms : BroadcastReceiver() {
    companion object {
        // Send calls and broadcast results run on the main thread. A successful
        // SmsManager invocation alone does not imply carrier acceptance.
        private val callbacks = mutableMapOf<String, (String) -> Unit>()
        private val worker = Executors.newSingleThreadExecutor()
        private fun state(context: Context, care: Boolean = false) = context.getSharedPreferences(if (care) "care-sms" else "sos-sms", Context.MODE_PRIVATE)
        fun status(context: Context, id: String? = null, care: Boolean = false): String? {
            val record = state(context, care)
            val latest = record.getString("id", null)
            return record.getString("status/${id ?: latest}", null)
                ?: if (id == null || id == latest) record.getString("status", "") else null
        }

        fun permitted(context: Context) =
            context.checkSelfPermission(Manifest.permission.SEND_SMS) == PackageManager.PERMISSION_GRANTED

        fun submit(context: Context, number: String, message: String, care: Boolean = false, complete: (String) -> Unit) {
            val id = UUID.randomUUID().toString()
            val main = Handler(context.mainLooper)
            val record = state(context, care)
            val edit = record.edit()
            val previous = record.getString("id", null)
            if (previous != null && !record.contains("status/$previous")) {
                edit.putString("status/$previous", status(context, care = care))
                if (!record.contains("parts/$previous") && record.getString("progressId", null) == previous) {
                    edit.putStringSet("parts/$previous", record.getStringSet("parts", emptySet()))
                }
            }
            val history = record.getString("history", previous).orEmpty().split(',').filter { it.isNotEmpty() } + id
            for (expired in history.dropLast(10)) {
                if (status(context, expired, care) == "pending") Log.d("TapCallSms", "expired pending submission")
                edit.remove("status/$expired").remove("parts/$expired")
            }
            edit.putString("history", history.takeLast(10).joinToString(","))
                .putString("id", id).putString("status/$id", "pending").remove("status")
                .remove("progressId").remove("parts").apply()
            callbacks[id] = complete
            // Keep the broadcast receiver within its time budget. Late results
            // remain recorded and must never cause an automatic resend.
            main.postDelayed({ callbacks.remove(id)?.invoke("pending") }, 6500)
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
                            .putExtra("care", care).putExtra("id", id).putExtra("parts", parts.size)
                        PendingIntent.getBroadcast(context, 0, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_ONE_SHOT)
                    })
                    if (parts.size == 1) manager.sendTextMessage("+$number", null, parts.first(), callbacks.first(), null)
                    else manager.sendMultipartTextMessage("+$number", null, parts, callbacks, null)
                } catch (e: RuntimeException) {
                    Log.d("TapCallSms", "submission failed type=${e.javaClass.simpleName}")
                    main.post {
                        if (record.contains("status/$id")) record.edit().putString("status/$id", "failed").apply()
                        callbacks.remove(id)?.invoke("failed")
                    }
                }
            }
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getStringExtra("id") ?: return
        val care = intent.getBooleanExtra("care", false)
        if (resultCode != Activity.RESULT_OK) {
            Log.d("TapCallSms", "carrier rejected submission code=$resultCode")
        }
        val record = state(context, care)
        if (status(context, id, care) != "pending") {
            callbacks.remove(id)?.invoke("pending")
            return
        }
        val count = intent.getIntExtra("parts", 1)
        val index = intent.data?.lastPathSegment ?: return
        val received = record.getStringSet("parts/$id", null) ?: if (record.getString("progressId", null) == id) record.getStringSet("parts", emptySet()).orEmpty() else emptySet()
        val parts = received + index
        val outcome = when {
            resultCode != Activity.RESULT_OK -> "failed"
            parts.size == count -> "submitted"
            else -> "pending"
        }
        if (outcome == "pending") record.edit().putStringSet("parts/$id", parts).apply()
        else {
            record.edit().putString("status/$id", outcome).remove("parts/$id").apply()
            callbacks.remove(id)?.invoke(outcome)
        }
    }
}
