package com.tapcall.two

import android.content.Context
import android.location.Location
import android.location.LocationManager
import android.os.CancellationSignal
import android.os.Handler
import android.os.HandlerThread
import androidx.core.location.LocationManagerCompat
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executor

/** All provider queries run off the call-launch thread. Never prompt during SOS. */
class SosLocation(context: Context) {
    private val manager = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
    private val thread = HandlerThread("sos-location").apply { start() }
    private val handler = Handler(thread.looper)
    private val executor = Executor { handler.post(it) }
    private val replies = mutableListOf<MethodChannel.Result>()
    private val signals = mutableSetOf<CancellationSignal>()
    private val timeout = Runnable { finish() }
    private var best: Location? = null

    fun request(reply: MethodChannel.Result) {
        handler.post {
            replies.add(reply)
            if (replies.size == 1) locate()
        }
    }

    private fun consider(fix: Location?) {
        if (fix == null) return
        val previous = best
        if (previous == null) {
            best = fix
            return
        }
        // Prefer accuracy among fixes obtained within ten seconds of each other.
        val ageDifference = fix.elapsedRealtimeNanos - previous.elapsedRealtimeNanos
        if (ageDifference > 10_000_000_000L ||
            (kotlin.math.abs(ageDifference) <= 10_000_000_000L && fix.accuracy <= previous.accuracy)) best = fix
    }

    private fun locate() {
        handler.postDelayed(timeout, 1800)
        for (provider in listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)) {
            val token = CancellationSignal()
            try {
                if (!manager.isProviderEnabled(provider)) continue
                consider(manager.getLastKnownLocation(provider))
                signals.add(token)
                LocationManagerCompat.getCurrentLocation(manager, provider, token, executor) { current ->
                    if (signals.remove(token)) {
                        consider(current)
                        if (signals.isEmpty()) finish()
                    }
                }
            } catch (_: RuntimeException) {
                signals.remove(token)
            }
        }
        if (signals.isEmpty()) finish()
    }

    private fun finish() {
        handler.removeCallbacks(timeout)
        signals.forEach { it.cancel() }
        signals.clear()
        val coordinates = best?.let { listOf(it.latitude, it.longitude) }
        best = null
        replies.forEach { it.success(coordinates) }
        replies.clear()
    }

    fun close() {
        handler.post {
            finish()
            thread.quitSafely()
        }
    }
}
