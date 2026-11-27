package com.tapcall.two

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.location.LocationManager
import android.os.Handler
import android.os.Looper
import android.os.CancellationSignal
import androidx.core.content.ContextCompat
import androidx.core.location.LocationManagerCompat
import io.flutter.plugin.common.MethodChannel

/** One approximate foreground fix, only after the caregiver selects local weather. */
class WeatherLocation(private val activity: MainActivity) {
    private var pending: MethodChannel.Result? = null
    private var cancellation: CancellationSignal? = null
    private val handler = Handler(Looper.getMainLooper())
    private val timeout = Runnable { finish(null) }

    fun request(reply: MethodChannel.Result) {
        if (pending != null) {
            reply.success(null)
            return
        }
        pending = reply
        if (activity.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED) {
            locate()
        } else activity.requestPermissions(arrayOf(Manifest.permission.ACCESS_COARSE_LOCATION), 101)
    }

    fun locate() {
        if (pending == null) return
        val manager = activity.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        if (activity.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) != PackageManager.PERMISSION_GRANTED ||
            !manager.isProviderEnabled(LocationManager.NETWORK_PROVIDER)) {
            finish(null)
            return
        }
        try {
            val signal = CancellationSignal()
            cancellation = signal
            handler.postDelayed(timeout, 12000)
            LocationManagerCompat.getCurrentLocation(manager, LocationManager.NETWORK_PROVIDER,
                signal, ContextCompat.getMainExecutor(activity)) { fix ->
                if (cancellation === signal) finish(fix?.let { listOf(it.latitude, it.longitude) })
            }
        } catch (_: RuntimeException) {
            finish(null)
        }
    }

    fun finish(coordinates: List<Double>?) {
        handler.removeCallbacks(timeout)
        val signal = cancellation
        cancellation = null
        signal?.cancel()
        pending?.success(coordinates)
        pending = null
    }
}
