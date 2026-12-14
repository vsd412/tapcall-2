package com.tapcall

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbManager
import android.os.SystemClock
import androidx.core.content.ContextCompat
import java.util.UUID
import java.util.concurrent.Executors

/** BLE starts SOS independently. Only the associated video uses the network. */
class CameraController(private val context: Context) {
    val wifi = CameraWifi(context)
    private val worker = Executors.newSingleThreadExecutor()
    private val sends = Executors.newSingleThreadExecutor()
    private val manager = context.getSystemService(UsbManager::class.java)
    private val permission = context.packageName + ".CAMERA_USB"
    private val now get() = SystemClock.elapsedRealtime()
    private var current: Run? = null
    private var state = "idle"
    private var delivery = ""
    private var size = 0
    private var gate: ClipApproval? = null
    private var signal: CameraEvent.Signal? = null
    private var permissionReceiver: BroadcastReceiver? = null

    private class Run(
        val number: String, val pre: Int, val suspects: Boolean, val trial: Boolean,
        val confirmedText: String, val suspectedText: String, val wireless: Boolean = false
    ) {
        val session = UUID.randomUUID().toString().replace("-", "")
        val frames = CameraFrames(session, trial, suspects)
        @Volatile var stopped = false
    }

    init { worker.execute { FallMms.prune(context) } }

    @Synchronized
    fun wireless(options: Map<*, *>) {
        if (current != null) return
        val score = options["score"] as? Int ?: return
        val id = options["id"] as? String ?: return
        val number = options["number"] as? String ?: return
        val run = Run(number, 10, score == 1, false, options["fall"] as? String ?: "",
            options["suspect"] as? String ?: "", true)
        if (score !in listOf(1, 100) || id.isBlank() || !armed(run)) {
            delivery = "permission"
            return
        }
        current = run
        gate = ClipApproval(id, number, if (score == 1) "suspect" else "fall", now)
        signal = null
        size = 0
        state = "wireless"
        delivery = "recording"
        worker.execute {
            try {
                val movie = wifi.fetch(score) { run.stopped }
                val kind = if (score == 1) "suspect" else "fall"
                received(run, CameraEvent.File(id, "event-$kind.mp4", movie.bytes.size, movie.ms), movie.bytes)
            } catch (_: Exception) {
                // The existing SOS flow is independent of video availability.
            } finally {
                complete(run, "done")
            }
        }
    }

    private fun armed(run: Run): Boolean {
        val settings = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        return run.number.matches(Regex("[1-9][0-9]{5,14}")) && SosSms.permitted(context) &&
            run.number == settings.getString("flutter.sos", null) &&
            run.number == settings.getString("flutter.video.number", null) &&
            !settings.getString("flutter.board", null).isNullOrEmpty() &&
            settings.getString("flutter.board", null) == settings.getString("flutter.video.board", null) &&
            !settings.getBoolean("flutter.fall.shadow", false) &&
            settings.getBoolean("flutter.fall.stand", false) &&
            (!run.suspects || settings.getBoolean("flutter.video.suspects", false))
    }

    @Synchronized
    fun status(): Map<String, Any?> {
        if (gate?.let { !it.closed && now - it.created > 90000 } == true) {
            gate?.close()
            signal = null
            delivery = "expired"
        }
        if (state in listOf("done", "failed") && gate?.closed != false) current = null
        return mapOf("state" to state, "active" to (current != null), "bytes" to size,
            "delivery" to if (delivery == "mms") FallMms.status(context) else delivery,
            "id" to signal?.id, "kind" to signal?.kind,
            "trial" to (current?.trial ?: false), "number" to current?.number)
    }

    @Synchronized
    fun start(options: Map<*, *>) {
        if (current != null) return
        val trial = options["trial"] != false
        val number = if (trial) "" else options["number"] as? String ?: ""
        val run = Run(number, if (options["pre"] == 5) 5 else 10, options["suspects"] == true,
            trial, options["fall"] as? String ?: "", options["suspect"] as? String ?: "")
        size = 0
        delivery = ""
        if (!trial && (!number.matches(Regex("[1-9][0-9]{5,14}")) ||
                !SosSms.permitted(context) || run.confirmedText.isBlank() || run.suspectedText.isBlank())) {
            state = "permission"
            return
        }
        val device = manager?.let { CameraUsb.find(it) }
        if (device == null) {
            state = "unplugged"
            return
        }
        gate?.close()
        gate = null
        signal = null
        current = run
        state = "connecting"
        fun connect() {
            worker.execute {
                try {
                    if (!run.stopped) CameraUsb.open(manager, device).use { monitor(run, CameraWire(it)) }
                } catch (e: Exception) {
                    complete(run, if (e.message == "busy") "busy" else "failed")
                }
            }
        }
        try {
            if (manager.hasPermission(device)) {
                connect()
                return
            }
            val receiver = object : BroadcastReceiver() {
                override fun onReceive(c: Context, intent: Intent) {
                    if (current !== run || run.stopped) return
                    unregister()
                    if (manager.hasPermission(device)) connect() else complete(run, "denied")
                }
            }
            ContextCompat.registerReceiver(context, receiver, IntentFilter(permission), ContextCompat.RECEIVER_NOT_EXPORTED)
            permissionReceiver = receiver
            val intent = Intent(permission).setPackage(context.packageName)
            manager.requestPermission(device, PendingIntent.getBroadcast(context, 0, intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
        } catch (_: Exception) {
            unregister()
            complete(run, "denied")
        }
    }

    private fun unregister() {
        permissionReceiver?.let { context.unregisterReceiver(it) }
        permissionReceiver = null
    }

    private fun monitor(run: Run, wire: CameraWire) {
        wire.start(run.session, run.pre, run.suspects, run.trial)
        val started = now
        var last = now
        var ended = false
        try {
            while (!run.stopped) {
                Thread.sleep(230)
                val output = wire.output()
                if (output.isNotEmpty()) last = now
                check(now - last < 20000)
                for (event in run.frames.feed(output)) {
                    if (run.stopped) break
                    when (event) {
                        is CameraEvent.File -> {
                            if (needsFile(run, event.id)) {
                                val clip = wire.clip(event)
                                received(run, event, clip)
                            }
                        }
                        CameraEvent.End -> ended = true
                        else -> report(run, event)
                    }
                }
                if (now - started > 2000 && !wire.running()) break
            }
            complete(run, if (ended) "done" else "failed")
        } finally {
            if (!ended) runCatching { wire.stop() }
        }
    }

    @Synchronized
    private fun needsFile(run: Run, id: String) =
        current === run && gate?.id == id && gate?.closed == false

    @Synchronized
    private fun report(run: Run, event: CameraEvent) {
        if (current !== run) return
        when (event) {
            CameraEvent.Ready -> state = "watching"
            is CameraEvent.Signal -> {
                val old = gate
                if (old?.id == event.id) {
                    if (old.closed) return
                    old.kind = event.kind
                } else {
                    if (old != null && !old.closed && now - old.created <= 90000) return
                    gate = ClipApproval(event.id, run.number, event.kind, now)
                    size = 0
                    delivery = "recording"
                }
                if (!run.trial) signal = event
            }
            is CameraEvent.Missing -> if (gate?.id == event.id) {
                delivery = "missing"
                gate?.close()
            }
            else -> Unit
        }
    }

    @Synchronized
    private fun received(run: Run, file: CameraEvent.File, movie: ByteArray) {
        if (!needsFile(run, file.id)) return
        if (run.trial) {
            val pdu = FallMmsPdu.encode("10000000000", run.confirmedText, movie, file.ms, "T" + run.session.take(16))
            size = pdu.size
            val carrier = runCatching { FallMms.carrier() }.getOrNull()
            delivery = if (carrier == null) "carrier" else if (size > carrier.second) "size" else "tested"
            gate?.close()
            return
        }
        size = movie.size
        gate?.attach(file, movie)
        delivery = "waiting"
        dispatch(run)
    }

    @Synchronized
    fun decide(id: String, number: String, send: Boolean) {
        val event = gate ?: return
        if (id != event.id) return
        signal = null
        if (event.closed) return
        event.allow(number, send)
        if (event.closed) {
            delivery = "cancelled"
            if (current?.wireless == true) {
                current?.stopped = true
                current = null
                wifi.cancel()
                state = "done"
            }
        }
        current?.let { dispatch(it) }
    }

    private fun dispatch(run: Run) {
        if (run.trial || run.stopped) return
        val event = gate ?: return
        val clip = event.take(now) ?: return
        val message = if (event.kind == "fall") run.confirmedText else run.suspectedText
        delivery = "preparing"
        sends.execute {
            if (run.stopped) return@execute
            if (run.wireless && !armed(run)) {
                synchronized(this) { if (gate === event) delivery = "cancelled" }
                return@execute
            }
            FallMms.submit(context, event.recipient, message, clip.bytes, clip.ms)
            synchronized(this) { if (gate === event) delivery = "mms" }
        }
    }

    @Synchronized
    private fun complete(run: Run, result: String) {
        if (current !== run) return
        state = if (result == "done" && run.trial && delivery.isEmpty()) "failed" else result
        if (delivery == "recording") {
            delivery = "missing"
            gate?.close()
        }
        // Keep a late event available during its SOS countdown.
        if (gate?.closed != false || run.trial) current = null
    }

    @Synchronized
    fun stop() {
        current?.stopped = true
        wifi.cancel()
        unregister()
        current = null
        gate?.close()
        gate = null
        signal = null
        state = "idle"
        delivery = ""
        size = 0
    }

    fun close() {
        stop()
        worker.shutdown()
        sends.shutdown()
    }
}
