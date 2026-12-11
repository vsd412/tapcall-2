package com.tapcall.two

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationManager
import android.os.Build
import android.os.CancellationSignal
import android.os.Handler
import android.os.HandlerThread
import android.os.SystemClock
import android.util.Log
import androidx.core.location.LocationManagerCompat
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executor

internal fun freshSosFix(nowNanos: Long, fixNanos: Long) =
    fixNanos > 0 && nowNanos - fixNanos in 0..300_000_000_000L

class SosLocation(private val context: Context) {
    private val manager = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
    private val thread = HandlerThread("sos-location").apply { start() }
    private val handler = Handler(thread.looper)
    private val executor = Executor { handler.post(it) }
    private val replies = mutableListOf<MethodChannel.Result>()
    private val signals = mutableSetOf<CancellationSignal>()
    private val timeout = Runnable { finish("timeout") }
    private var best: Location? = null
    private var bestFromCache = true
    private var cachedGrant = "none"
    private var lastWarm: Long? = null

    private fun granted(permission: String) =
        context.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    private fun grant() = when {
        granted(Manifest.permission.ACCESS_FINE_LOCATION) -> "fine"
        granted(Manifest.permission.ACCESS_COARSE_LOCATION) -> "coarse"
        else -> "none"
    }

    private fun cached(): Location? {
        val current = grant()
        if (cachedGrant != current) best = null
        cachedGrant = current
        return best?.takeIf { current != "none" && freshSosFix(SystemClock.elapsedRealtimeNanos(), it.elapsedRealtimeNanos) }
    }

    private fun consider(fix: Location?, level: String, fromCache: Boolean) {
        val previous = cached()
        if (fix == null || level != cachedGrant || !freshSosFix(SystemClock.elapsedRealtimeNanos(), fix.elapsedRealtimeNanos)) return
        val delta = fix.elapsedRealtimeNanos - (previous?.elapsedRealtimeNanos ?: 0L)
        if (previous == null || delta > 10_000_000_000L ||
            (kotlin.math.abs(delta) <= 10_000_000_000L && fix.accuracy < previous.accuracy)) {
            best = fix
            bestFromCache = fromCache
        }
    }

    private fun enabledProviders(level: String): List<String> {
        val candidates = buildList {
            if (Build.VERSION.SDK_INT >= 31) add(LocationManager.FUSED_PROVIDER)
            add(LocationManager.NETWORK_PROVIDER)
            if (level == "fine") add(LocationManager.GPS_PROVIDER)
        }
        return candidates.filter { provider ->
            try {
                manager.isProviderEnabled(provider)
            } catch (e: RuntimeException) {
                Log.d("TapCallLoc", "provider=$provider unavailable=${e.javaClass.simpleName}")
                false
            }
        }
    }

    fun request(reply: MethodChannel.Result, warm: Boolean = false, cacheOnly: Boolean = false) {
        handler.post {
            val start = SystemClock.elapsedRealtime()
            val fix = cached()
            val age = best?.let { (SystemClock.elapsedRealtimeNanos() - it.elapsedRealtimeNanos) / 1_000_000 }
            Log.d("TapCallLoc", "grant=$cachedGrant cacheAgeMs=$age warm=$warm")
            if (cachedGrant == "none" || (!warm && fix != null)) {
                reply.success(fix?.let { payload(it, true) })
                return@post
            }
            if (warm) {
                reply.success(null)
                if (lastWarm?.let { start - it < 120_000 } == true) return@post
                lastWarm = start
            } else {
                replies.add(reply)
            }
            if (signals.isNotEmpty()) {
                if (cacheOnly) {
                    replies.remove(reply)
                    reply.success(null)
                } else if (!warm && replies.size == 1) {
                    // An SOS joining foreground pre-warm has a shorter deadline.
                    handler.removeCallbacks(timeout)
                    handler.postDelayed(timeout, 2500L)
                }
                return@post
            }
            val level = cachedGrant
            val providers = enabledProviders(level)
            Log.d("TapCallLoc", "enabled=$providers")
            for (provider in providers) {
                try {
                    val last = manager.getLastKnownLocation(provider)
                    val ageMs = last?.let { (SystemClock.elapsedRealtimeNanos() - it.elapsedRealtimeNanos) / 1_000_000 }
                    Log.d("TapCallLoc", "provider=$provider lastKnownAgeMs=$ageMs")
                    consider(last, level, true)
                } catch (e: RuntimeException) {
                    Log.d("TapCallLoc", "lastKnown=$provider error=${e.javaClass.simpleName}")
                }
            }
            if (!warm && (cacheOnly || cached() != null)) {
                finish("cache")
                return@post
            }
            startLive(providers, level, warm, start)
        }
    }

    private fun startLive(providers: List<String>, level: String, warm: Boolean, start: Long) {
        handler.postDelayed(timeout, if (warm) 10_000L else 2500L)
        for (provider in providers) {
            val token = CancellationSignal()
            signals.add(token)
            try {
                LocationManagerCompat.getCurrentLocation(manager, provider, token, executor) { current ->
                    if (signals.remove(token)) {
                        Log.d("TapCallLoc", "provider=$provider callbackMs=${SystemClock.elapsedRealtime() - start} fix=${current != null}")
                        consider(current, level, false)
                        if (signals.isEmpty() || (replies.isNotEmpty() && cached() != null)) finish("callback")
                    }
                }
            } catch (e: RuntimeException) {
                signals.remove(token)
                Log.d("TapCallLoc", "provider=$provider error=${e.javaClass.simpleName}")
            }
        }
        if (signals.isEmpty()) finish("no active provider")
    }

    private fun finish(reason: String) {
        handler.removeCallbacks(timeout)
        for (token in signals) {
            try {
                token.cancel()
            } catch (e: RuntimeException) {
                Log.d("TapCallLoc", "cancel error=${e.javaClass.simpleName}")
            }
        }
        signals.clear()
        val coordinates = cached()?.let { payload(it, bestFromCache) }
        Log.d("TapCallLoc", "finish=$reason fresh=${coordinates != null}")
        replies.forEach { it.success(coordinates) }
        replies.clear()
    }

    private fun payload(fix: Location, cached: Boolean) = mapOf(
        "latitude" to fix.latitude, "longitude" to fix.longitude, "cached" to cached,
        "ageMs" to (SystemClock.elapsedRealtimeNanos() - fix.elapsedRealtimeNanos) / 1_000_000L
    )

    fun close() {
        handler.post {
            finish("closed")
            thread.quitSafely()
        }
    }
}
