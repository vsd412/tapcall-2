package org.motionstudy.live

import android.app.*
import android.content.Intent
import android.content.pm.ServiceInfo
import android.hardware.*
import android.media.AudioManager
import android.media.ToneGenerator
import android.os.*
import java.lang.ref.WeakReference

/** Runs only during an explicit, wired demo. No pending intents that call or send. */
class LiveService : Service(), SensorEventListener {
    companion object {
        private const val CHANNEL = "motion.stream"
        private const val NOTICE = 181
        private var holder = WeakReference<LiveService>(null)
        internal val current get() = holder.get()
        internal var observer: (() -> Unit)? = null
    }

    private val main = Handler(Looper.getMainLooper())
    private val sensors by lazy { getSystemService(SensorManager::class.java) }
    private val notifications by lazy { getSystemService(NotificationManager::class.java) }
    private var client: UsbStream.Client? = null
    private var sound: ToneGenerator? = null
    private var engine = LiveDetector()
    private var nextPaint = 0L
    private var clockOffset = 0L
    private val timeout = Runnable { if (client == null) stopSelf() }
    internal val connected get() = client?.open == true
    internal val threshold get() = engine.threshold
    internal var tone = false
        private set
    internal var help = false
        private set
    internal var frame: LiveDetector.Frame? = null
        private set
    internal var last: Trigger? = null
        private set

    override fun onBind(intent: Intent?) = null

    private fun notification(): Notification {
        val show = PendingIntent.getActivity(this,0,Intent(this, LiveActivity::class.java)
            .setAction(Intent.ACTION_MAIN), PendingIntent.FLAG_IMMUTABLE)
        val stop = PendingIntent.getService(this,1,Intent(this,javaClass)
            .setAction("stop"), PendingIntent.FLAG_IMMUTABLE)
        return Notification.Builder(this,CHANNEL)
            .setContentTitle(getString(R.string.head))
            .setContentText(getString(if (help && last != null) R.string.options else R.string.background))
            .setContentIntent(show).setSmallIcon(R.drawable.motion)
            .setOnlyAlertOnce(true).setOngoing(true).setShowWhen(false)
            .addAction(Notification.Action.Builder(null as android.graphics.drawable.Icon?,
                getString(R.string.stop),stop).build()).build()
    }

    override fun onCreate() {
        super.onCreate()
        holder = WeakReference(this)
        notifications.createNotificationChannel(NotificationChannel(CHANNEL, getString(R.string.title),
            NotificationManager.IMPORTANCE_LOW).apply { setSound(null,null) })
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == "stop") {
            stopSelf()
            return START_NOT_STICKY
        }
        if (Build.VERSION.SDK_INT >= 34)
            startForeground(NOTICE, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_HEALTH)
        else startForeground(NOTICE, notification())
        UsbStream.listen(this)
        main.removeCallbacks(timeout)
        if (!connected) main.postDelayed(timeout,15_000)
        observer?.invoke()
        return START_NOT_STICKY
    }

    internal fun unavailable() { stopSelf() }

    internal fun attach(connection: UsbStream.Client) {
        val sensor = sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER,true)
            ?: sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER,false)
        if (sensor == null || !sensors.registerListener(this,sensor,20000,0)) {
            connection.close()
            unavailable()
            return
        }
        main.removeCallbacks(timeout)
        client = connection
        engine = LiveDetector()
        clockOffset = System.currentTimeMillis() - SystemClock.elapsedRealtime()
        tone = false
        help = false
        last = null
        frame = null
        nextPaint = 0
        observer?.invoke()
    }

    internal fun detach(connection: UsbStream.Client) {
        if (client !== connection) return
        stopSelf()
    }

    override fun onDestroy() {
        UsbStream.leave(this)
        main.removeCallbacks(timeout)
        sensors.unregisterListener(this)
        client?.close()
        client = null
        sound?.release()
        sound = null
        if (current === this) holder.clear()
        observer?.invoke()
        super.onDestroy()
    }

    internal fun command(connection: UsbStream.Client, code: Char) {
        if (client === connection) control(code)
    }

    internal fun control(code: Char) {
        if (!connected) return
        when (code) {
            'L' -> engine.threshold = 0.65
            'M' -> engine.threshold = 0.8
            'H' -> engine.threshold = 0.9
            'T', 't' -> {
                tone = code == 'T'
                if (!tone) sound?.stopTone()
            }
            'A', 'a' -> {
                help = code == 'A'
                notifications.notify(NOTICE, notification())
            }
        }
        observer?.invoke()
    }

    override fun onSensorChanged(e: SensorEvent) {
        val target = client ?: return
        if (!target.open) return
        val now = SystemClock.elapsedRealtime()
        engine.accept(e.timestamp,clockOffset + e.timestamp/1_000_000,e.values) { f ->
            frame = f
            target.send(f.wire(tone,help,threshold))
            if (f.trigger != null && target.open) {
                last = f.trigger
                if (tone) runCatching {
                    if (sound == null) sound = ToneGenerator(AudioManager.STREAM_MUSIC,85)
                    sound?.startTone(ToneGenerator.TONE_PROP_ACK,400)
                }
                if (help) notifications.notify(NOTICE,notification())
            }
            if (f.trigger != null || f.number == 1L || now >= nextPaint) {
                nextPaint = now + 100
                observer?.invoke()
            }
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
}
