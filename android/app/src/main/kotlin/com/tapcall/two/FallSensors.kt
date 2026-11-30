package com.tapcall.two

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.ImageFormat
import android.hardware.*
import android.hardware.camera2.*
import android.media.Image
import android.media.ImageReader
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Size
import io.flutter.plugin.common.EventChannel
import kotlin.math.*

/** Foreground-only acquisition. Flutter receives scalar measurements only. */
class FallSensors(private val activity: Activity) : EventChannel.StreamHandler, SensorEventListener {
    private val sensors = activity.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private var sink: EventChannel.EventSink? = null
    private var mode: String? = null
    private var resumed = false
    private var generation = 0
    private var gyro = FloatArray(3)
    private var gyroTime = 0L
    private var lastSample = 0L
    private var camera: CameraDevice? = null
    private var reader: ImageReader? = null

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        stop()
        mode = arguments as? String
        sink = events
        start()
    }
    override fun onCancel(arguments: Any?) {
        mode = null
        sink = null
        stop()
    }
    fun foreground(value: Boolean) {
        resumed = value
        if (value) start() else stop()
    }

    private fun stop() {
        generation++
        sensors.unregisterListener(this)
        camera?.close()
        reader?.close()
        camera = null
        reader = null
        gyroTime = 0
        lastSample = 0
    }

    private fun unavailable() {
        stop()
        sink?.success(emptyList<Double>())
    }

    private fun start() {
        if (!resumed || sink == null) return
        stop()
        sink?.success(listOf(-1.0)) // reset windows across interruptions
        try {
            if (mode == "carried") {
                for (type in listOf(Sensor.TYPE_GYROSCOPE, Sensor.TYPE_ACCELEROMETER)) {
                    val sensor = sensors.getDefaultSensor(type)
                    if (sensor == null || !sensors.registerListener(this, sensor, 20000)) {
                        unavailable()
                        return
                    }
                }
            } else startCamera()
        } catch (_: Exception) { unavailable() }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
    override fun onSensorChanged(e: SensorEvent) {
        if (e.sensor.type == Sensor.TYPE_GYROSCOPE) {
            gyro = e.values.copyOf(3)
            gyroTime = e.timestamp
        } else if (abs(e.timestamp - gyroTime) < 120000000 && e.timestamp-lastSample >= 35000000) {
            if (e.timestamp-lastSample > 180000000) sink?.success(listOf(-1.0))
            lastSample = e.timestamp
            sink?.success(e.values.take(3).map { it.toDouble()/SensorManager.GRAVITY_EARTH } +
                gyro.map { it.toDouble() })
        }
    }

    private fun startCamera() {
        if (activity.checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            unavailable()
            return
        }
        val manager = activity.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        val id = manager.cameraIdList.first {
            manager.getCameraCharacteristics(it)[CameraCharacteristics.LENS_FACING] == CameraCharacteristics.LENS_FACING_FRONT
        }
        val info = manager.getCameraCharacteristics(id)
        val sizes = info[CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP]!!
            .getOutputSizes(ImageFormat.YUV_420_888)
        val size = sizes.minBy { abs(it.width * it.height - 320 * 240) }
        val target = ImageReader.newInstance(size.width, size.height, ImageFormat.YUV_420_888, 2)
        reader = target
        val current = generation
        val main = Handler(Looper.getMainLooper())
        val pose = ForegroundPose(size, info[CameraCharacteristics.SENSOR_ORIENTATION] ?: 0)
        var lastFrame = 0L
        target.setOnImageAvailableListener({ source ->
            if (current == generation) source.acquireLatestImage()?.use { frame ->
                val now = SystemClock.elapsedRealtime()
                if (now-lastFrame >= 85) {
                    lastFrame = now
                    @Suppress("DEPRECATION")
                    val rotation = activity.windowManager.defaultDisplay.rotation * 90
                    sink?.success(pose.measure(frame, rotation, now/1000.0))
                }
            }
        }, main)
        manager.openCamera(id, object : CameraDevice.StateCallback() {
            override fun onDisconnected(dev: CameraDevice) { dev.close(); if (current == generation) unavailable() }
            override fun onError(dev: CameraDevice, error: Int) = onDisconnected(dev)
            override fun onOpened(dev: CameraDevice) {
                if (current != generation) { dev.close(); return }
                camera = dev
                try {
                    @Suppress("DEPRECATION")
                    dev.createCaptureSession(listOf(target.surface), object : CameraCaptureSession.StateCallback() {
                        override fun onConfigureFailed(session: CameraCaptureSession) { if (current == generation) unavailable() }
                        override fun onConfigured(session: CameraCaptureSession) {
                            if (current != generation) return
                            try {
                                val request = dev.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW)
                                request.addTarget(target.surface)
                                session.setRepeatingRequest(request.build(), null, main)
                            } catch (_: Exception) { unavailable() }
                        }
                    }, main)
                } catch (_: Exception) { unavailable() }
            }
        }, main)
    }
}

/** A stationary empty-room reference on a sparse luma grid, held only in RAM. */
private class ForegroundPose(private val size: Size, private val orientation: Int) {
    private val background = DoubleArray(32*24)
    private var initialized = false
    fun measure(frame: Image, display: Int, seconds: Double): List<Double> {
        val plane = frame.planes[0]
        val buffer = plane.buffer
        var count = 0
        var sum = 0.0
        var light = 0
        var left = 32
        var right = 0
        var top = 24
        var bottom = 0
        val angle = (orientation + display) % 360
        for (y in 0 until 24) for (x in 0 until 32) {
            val i = y * 32 + x
            val row = y * size.height / 24
            val column = x * size.width / 32
            val offset = row * plane.rowStride + column * plane.pixelStride
            val value = buffer.get(offset).toInt() and 255
            light += value
            if (!initialized) background[i] = value.toDouble()
            if (abs(value - background[i]) > 28) {
                left = min(left, x)
                right = max(right, x)
                top = min(top, y)
                bottom = max(bottom, y)
                sum += when (angle) {
                    90 -> (x + .5) / 32
                    180 -> 1 - (y + .5) / 24
                    270 -> 1 - (x + .5) / 32
                    else -> (y + .5) / 24
                }
                count++
            } else background[i] += .02*(value-background[i])
        }
        initialized = true
        if (count !in 12..460) return listOf(0.0,1.0,0.0,seconds)
        val width = (right-left+1)*size.width/32.0
        val height = (bottom-top+1)*size.height/24.0
        val fill = count.toDouble()/((right-left+1)*(bottom-top+1))
        val quality = min((light/768.0/65).coerceIn(0.0,1.0), (fill*1.7).coerceAtMost(1.0))
        val aspect = if (angle % 180 == 0) height / width else width / height
        return listOf(sum / count, aspect, quality, seconds)
    }
}
