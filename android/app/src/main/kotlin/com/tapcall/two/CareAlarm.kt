package com.tapcall.two

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import java.util.concurrent.Executors

internal enum class CareAction { CANCEL, SCHEDULE, ALERT }

internal fun careAction(now: Long, deadline: Long, window: Long, claimed: Long) = when {
    deadline <= 0 || window <= 0 || window == claimed -> CareAction.CANCEL
    now < deadline -> CareAction.SCHEDULE
    else -> CareAction.ALERT
}

internal fun careTargets(numbers: Collection<String>) =
    numbers.filter { it.matches(Regex("[1-9][0-9]{5,14}")) }.distinct()

internal fun careResult(total: Int, accepted: Int, unknown: Int) = when {
    accepted == total -> "submitted"
    accepted + unknown == total -> "pending"
    accepted + unknown == 0 -> "failed"
    else -> "partial"
}

class CareAlarm : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val pending = goAsync()
        sync(context.applicationContext, null) { pending.finish() }
    }

    companion object {
        // One serial queue orders Flutter updates, boot restoration and alarm delivery.
        private val worker = Executors.newSingleThreadExecutor()
        private fun prefs(c: Context) = c.getSharedPreferences("care-timeout", Context.MODE_PRIVATE)

        fun sync(c: Context, config: Map<*, *>?, done: (String) -> Unit) {
            worker.execute {
                try {
                    val p = prefs(c)
                    if (config != null) {
                        val numbers = (config["numbers"] as? List<*>)?.filterIsInstance<String>().orEmpty()
                        check(p.edit()
                            .putLong("deadline", (config["deadline"] as Number).toLong())
                            .putLong("window", (config["window"] as Number).toLong())
                            .putBoolean("live", config["live"] == true)
                            .putStringSet("numbers", careTargets(numbers).toSet())
                            .putString("message", config["message"] as String)
                            .commit())
                    }
                    val manager = c.getSystemService(AlarmManager::class.java)
                    val token = PendingIntent.getBroadcast(c, 0, Intent(c, CareAlarm::class.java), PendingIntent.FLAG_IMMUTABLE)
                    val deadline = p.getLong("deadline", 0)
                    val window = p.getLong("window", 0)
                    when (careAction(System.currentTimeMillis(), deadline, window, p.getLong("claimed", 0))) {
                        CareAction.CANCEL -> {
                            manager.cancel(token)
                            done(if (window != 0L) p.getString("result", null) ?: "claimed" else "off")
                        }
                        CareAction.SCHEDULE -> {
                            manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, deadline, token)
                            done("armed")
                        }
                        CareAction.ALERT -> {
                            // Claim before submission. A stale broadcast always re-reads the current window.
                            check(p.edit().putLong("claimed", window).putString("result", "claimed").commit())
                            manager.cancel(token)
                            send(c, p.getStringSet("numbers", null).orEmpty(), p.getString("message", "").orEmpty(),
                                p.getBoolean("live", false)) { status ->
                                if (p.getLong("claimed", 0) == window) p.edit().putString("result", status).apply()
                                done(status)
                            }
                        }
                    }
                } catch (_: RuntimeException) {
                    Log.w("CareAlarm", "Unable to schedule check-in alert")
                    done("failed")
                }
            }
        }

        fun send(c: Context, numbers: Collection<String>, message: String, live: Boolean, done: (String) -> Unit) {
            val targets = careTargets(numbers)
            if (!live || targets.isEmpty()) {
                Log.i("CareAlarm", "Simulated SMS only. Recipient count=${targets.size}")
                done("simulated")
                return
            }
            if (!SosSms.permitted(c)) {
                done("failed")
                return
            }
            android.os.Handler(c.mainLooper).post {
                var pending = targets.size
                var accepted = 0
                var unknown = 0
                for (number in targets) {
                    SosSms.submit(c, number, message, care = true) { status ->
                        if (status == "submitted") accepted++
                        if (status == "pending") unknown++
                        if (--pending == 0) {
                            val result = careResult(targets.size, accepted, unknown)
                            Log.i("CareAlarm", "SMS submissions=$accepted/${targets.size}")
                            done(result)
                        }
                    }
                }
            }
        }
    }
}
