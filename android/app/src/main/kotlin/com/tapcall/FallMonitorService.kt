package com.tapcall

import android.app.*
import android.content.*
import android.content.pm.ServiceInfo
import android.hardware.*
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.*
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import java.util.ArrayDeque

class FallMonitorService : Service(), SensorEventListener {
    companion object {
        const val ALERT = 7402
        @Synchronized fun prefs(c: Context): SharedPreferences {
            val state = c.getSharedPreferences("fall.monitor", Context.MODE_PRIVATE)
            val boot = android.provider.Settings.Global.getInt(c.contentResolver, android.provider.Settings.Global.BOOT_COUNT, -1)
            if (state.getInt("boot", -2) != boot) {
                // Elapsed-realtime deadlines and cooldowns belong to a single boot.
                state.edit().putInt("boot", boot).remove("pending").remove("action").remove("detected").apply()
            }
            return state
        }
        fun sensor(sm: SensorManager) = sm.getDefaultSensor(Sensor.TYPE_ACCELEROMETER, true)
            ?: sm.getDefaultSensor(Sensor.TYPE_ACCELEROMETER, false)
        @Volatile var running = false
        @Volatile var locked = false
        @Volatile var samples = 0L
        @Volatile var gaps = 0L
        @Volatile var delayMs = 0L
        @Volatile var liveG = 0.0
        @Volatile var last = FallClassifier.Reading(0.0, DoubleArray(8))
        @Volatile var sampleMs = 0L
    }
    private val sm by lazy { getSystemService(SensorManager::class.java) }
    private val notifications by lazy { getSystemService(NotificationManager::class.java) }
    private val state by lazy { prefs(this) }
    private val thread = HandlerThread("tapcall-fall-sensor")
    private var lock: PowerManager.WakeLock? = null
    private data class Sample(val time: Long, val axes: DoubleArray)
    private val ring = ArrayDeque<Sample>(150)
    private val alarmSound = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
    override fun onBind(intent: Intent?) = null
    override fun onCreate() {
        super.onCreate()
        thread.start()
        if (Build.VERSION.SDK_INT >= 26) {
            notifications.createNotificationChannel(NotificationChannel("fall.monitor", getString(R.string.fall_monitor), NotificationManager.IMPORTANCE_LOW))
            notifications.createNotificationChannel(NotificationChannel("fall.alert", getString(R.string.fall_alert), NotificationManager.IMPORTANCE_HIGH).apply {
                enableVibration(true)
                setSound(alarmSound, AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build())
            })
        }
    }
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == "stop") {
            state.edit().putBoolean("stopped", true).apply()
            stopSelf()
            return START_NOT_STICKY
        }
        val stop = PendingIntent.getService(this, 0, Intent(this, javaClass).setAction("stop"), PendingIntent.FLAG_IMMUTABLE)
        val ongoing = NotificationCompat.Builder(this,"fall.monitor").setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(getString(R.string.fall_monitor)).setOngoing(true).setSilent(true)
            .addAction(0, getString(R.string.fall_stop), stop).build()
        ServiceCompat.startForeground(this, 7401, ongoing, if (Build.VERSION.SDK_INT >= 34) ServiceInfo.FOREGROUND_SERVICE_TYPE_HEALTH else 0)
        if (intent != null) state.edit().putLong("threshold", intent.getDoubleExtra("threshold", 0.8).toBits())
            .putInt("seconds", intent.getIntExtra("seconds", 30))
            .putBoolean("shadow", UsbShadow.forced ?: intent.getBooleanExtra("shadow", false))
            .putBoolean("neural", intent.getBooleanExtra("neural", true)).apply()
        if (!running) {
            val accel = sensor(sm)
            if (accel == null || state.getBoolean("stopped", false)) { stopSelf(); return START_NOT_STICKY }
            if (!accel.isWakeUpSensor) {
                lock = getSystemService(PowerManager::class.java).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK,"TapCall:FallMonitor").apply { acquire() }
                locked = true
            }
            samples = 0; gaps = 0; delayMs = 0; sampleMs = 0; liveG = 0.0
            last = FallClassifier.Reading(0.0, DoubleArray(8))
            running = sm.registerListener(this, accel, 20000, if (accel.isWakeUpSensor) 500000 else 0, Handler(thread.looper))
            if (!running) stopSelf()
        }
        return START_STICKY
    }
    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
    override fun onSensorChanged(e: SensorEvent) {
        val current = Sample(e.timestamp, DoubleArray(3) { e.values[it].toDouble() / 9.80665 })
        val previous = raw
        if (previous != null && current.time <= previous.time) return
        raw = current
        samples++
        sampleMs = current.time / 1000000
        val now = SystemClock.elapsedRealtime()
        delayMs = maxOf(delayMs, now - sampleMs)
        liveG = kotlin.math.sqrt(current.axes.sumOf { it * it })
        if (previous == null || current.time - previous.time > 250000000L) {
            if (previous != null) gaps++
            ring.clear()
            ring.addLast(current)
            nextTime = current.time + 20000000L
            return
        }
        while (nextTime <= current.time) {
            val t = (nextTime - previous.time).toDouble() / (current.time - previous.time)
            val axes = DoubleArray(3) { previous.axes[it] + t * (current.axes[it] - previous.axes[it]) }
            if (ring.size == 150) ring.removeFirst()
            ring.addLast(Sample(nextTime, axes))
            nextTime += 20000000L
            evaluate(now)
        }
    }
    private var raw: Sample? = null
    private var nextTime = 0L
    private fun evaluate(now: Long) {
        if (!running || ring.size<150) return
        val reading = FallClassifier.classify(ring.map { it.axes }, state.getBoolean("neural", true))
        last = reading
        val previousDetection = state.getLong("detected", -60000)
        if (reading.score < Double.fromBits(state.getLong("threshold", 0.8.toBits())) || now - previousDetection in 0L..59999L || state.contains("pending")) return
        val id = UUID.randomUUID().toString()
        val deadline = now + state.getInt("seconds", 30) * 1000L
        val event = JSONObject().put("id", id).put("deadline", deadline).put("score", reading.score)
            .put("features", JSONArray(reading.features.toList())).put("at", System.currentTimeMillis())
        synchronized(FallMonitorService::class.java) {
            val edit = state.edit().putLong("detected", now)
            if (state.getBoolean("shadow", false)) {
                val history = JSONArray(state.getString("shadows","[]"))
                val oldest = System.currentTimeMillis() - 30L * 24 * 60 * 60 * 1000
                while (history.length()>0 && history.getJSONObject(0).getLong("at")<oldest) history.remove(0)
                history.put(event.put("outcome","shadow_detected"))
                edit.putString("shadows", history.toString()).apply()
                return
            }
            edit.putString("pending", event.toString()).commit()
        }
        postAlert(id, deadline, reading)
    }

    private fun postAlert(id: String, deadline: Long, reading: FallClassifier.Reading) {
        fun activity(action: String): PendingIntent {
            val intent = Intent(this, MainActivity::class.java).setAction(action).putExtra("fall_alert_id", id)
                .putExtra("fall_alert_score", reading.score).putExtra("fall_alert_deadline_ms", deadline)
                .putExtra("fall_alert_features", reading.features)
            return PendingIntent.getActivity(this, id.hashCode(), intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        }
        val launch = activity("fall.open")
        Handler(Looper.getMainLooper()).post {
            val active = state.getString("pending", null) ?: return@post
            if (JSONObject(active).getString("id") != id) return@post
            notifications.notify(ALERT, NotificationCompat.Builder(this,"fall.alert").setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(getString(R.string.fall_alert)).setCategory(NotificationCompat.CATEGORY_ALARM)
            .setPriority(NotificationCompat.PRIORITY_MAX).setSound(alarmSound, android.media.AudioManager.STREAM_ALARM).setVibrate(longArrayOf(0, 500, 200, 500))
            .setContentIntent(launch).setFullScreenIntent(launch, true)
            .addAction(0, getString(R.string.fall_ok), activity("fall.ok"))
            .addAction(0, getString(R.string.fall_call), activity("fall.sos")).build())
        }
    }
    override fun onDestroy() {
        running = false
        sm.unregisterListener(this)
        thread.quitSafely()
        thread.join(1000)
        lock?.let { if (it.isHeld) it.release() }
        locked = false; running = false
        super.onDestroy()
    }
}
