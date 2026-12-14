package com.tapcall

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.telephony.SmsManager
import android.telephony.SubscriptionManager
import androidx.core.content.FileProvider
import java.io.File
import java.util.UUID

/** Submission result only. A carrier callback is not a delivery receipt. */
class FallMms : BroadcastReceiver() {
    companion object {
        private const val TTL = 15 * 60_000L
        private fun prefs(c: Context) = c.getSharedPreferences("camera-mms", Context.MODE_PRIVATE)
        private fun folder(c: Context) = File(c.cacheDir, "fall-mms")
        private fun file(c: Context, id: String) = File(folder(c), "$id.pdu")
        private fun uri(c: Context, id: String) =
            FileProvider.getUriForFile(c, c.packageName + ".fallmms", file(c, id))
        private val main = Handler(Looper.getMainLooper())

        fun status(c: Context): String = prefs(c).getString("state", "").orEmpty()

        fun prune(c: Context) {
            val cutoff = System.currentTimeMillis() - TTL
            folder(c).listFiles()?.filter { it.name.matches(Regex("[a-f0-9]{32}\\.pdu")) &&
                it.lastModified() <= cutoff }?.forEach { finish(c, it.nameWithoutExtension, "unknown") }
        }

        private fun finish(c: Context, id: String, state: String) {
            val record = prefs(c)
            if (record.getString("id", null) == id && status(c) in listOf("pending", "unknown")) {
                record.edit().putString("state", state).apply()
            }
            runCatching { c.revokeUriPermission(uri(c, id), Intent.FLAG_GRANT_READ_URI_PERMISSION) }
            file(c, id).delete()
        }

        @Suppress("DEPRECATION")
        fun carrier(): Pair<SmsManager, Int>? {
            val sim = SubscriptionManager.getDefaultSmsSubscriptionId()
            if (sim < 0 || sim == Int.MAX_VALUE) return null
            val manager = SmsManager.getSmsManagerForSubscriptionId(sim)
            val config = manager.carrierConfigValues
            if (!config.getBoolean(SmsManager.MMS_CONFIG_MMS_ENABLED, true)) return null
            val limit = config.getInt(SmsManager.MMS_CONFIG_MAX_MESSAGE_SIZE, 300 * 1024)
            return manager to limit.coerceAtMost(4000000)
        }

        // Called on a worker only after the associated alert has been approved.
        fun submit(c: Context, number: String, text: String, video: ByteArray, duration: Long): String {
            val id = UUID.randomUUID().toString().replace("-", "")
            fun result(value: String): String {
                prefs(c).edit().putString("id", id).putString("state", value)
                    .remove("resultCode").commit()
                return value
            }
            try {
                if (!SosSms.permitted(c)) return result("permission")
                val (manager, limit) = carrier() ?: return result("carrier")
                val data = FallMmsPdu.encode(number, text, video, duration, "T" + id.take(16))
                if (data.size > limit) return result("size")
                folder(c).mkdirs()
                file(c, id).writeBytes(data)
                val intent = Intent(c, FallMms::class.java).setData(Uri.parse("tapcall://mms/$id"))
                val callback = PendingIntent.getBroadcast(c, 0, intent,
                    PendingIntent.FLAG_ONE_SHOT or PendingIntent.FLAG_IMMUTABLE)
                result("pending")
                manager.sendMultimediaMessage(c, uri(c, id), null, null, callback)
                main.postDelayed({
                    if (file(c, id).exists()) finish(c, id, "unknown")
                }, TTL)
                return status(c)
            } catch (_: Exception) {
                file(c, id).delete()
                return result("failed")
            }
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.data?.lastPathSegment ?: return
        if (id.matches(Regex("[a-f0-9]{32}"))) {
            if (prefs(context).getString("id", null) == id) {
                prefs(context).edit().putInt("resultCode", resultCode).apply()
            }
            finish(context, id, if (resultCode == Activity.RESULT_OK) "submitted" else "failed")
        }
    }
}
