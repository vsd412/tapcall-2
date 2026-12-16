package com.tapcall

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.ContentUris
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.ContactsContract.RawContacts
import android.provider.ContactsContract.Data
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val voiceInput by lazy { VoiceInput(this) }
    private var pendingPhone: Pair<String, MethodChannel.Result>? = null
    private var microphoneReply: MethodChannel.Result? = null
    private val fallSensors by lazy { FallSensors(this) }
    private val fallVoice by lazy { FallVoice(this) { tools.speaking } }
    private var micReply: MethodChannel.Result? = null
    private var cameraReply: MethodChannel.Result? = null
    private val weatherLocation by lazy { WeatherLocation(this) }
    private val sosLocation = lazy { SosLocation(applicationContext) }
    private var locationReply: MethodChannel.Result? = null
    private val tools by lazy { DeviceTools(this) }
    private val cameraController = lazy { CameraController(applicationContext) }
    private data class Shortcut(val uri: Uri, val client: String, val mime: String, val displayName: String?)

    private val videoPermissions = arrayOf(Manifest.permission.READ_CONTACTS, Manifest.permission.CALL_PHONE)
    private val lookup = Executors.newSingleThreadExecutor()
    private var permissionReply: MethodChannel.Result? = null
    private var lookupGrantPending = false
    private var smsPermissionReply: MethodChannel.Result? = null
    private val clients = listOf("com.whatsapp", "com.whatsapp.w4b")
    private val videoTypes = clients.map { "vnd.android.cursor.item/vnd.$it.video.call" }

    // The launch reply arrives before WhatsApp necessarily takes focus.
    private var blockedUntil = 0L
    private var foregroundGeneration = 0
    private var resumed = false
    private val now: Long get() = android.os.SystemClock.elapsedRealtime()

    private val fallState by lazy { FallMonitorService.prefs(this) }
    private fun lockAlert(active: Boolean) {
        if (Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(active)
            setTurnScreenOn(active)
        }
    }
    private fun acceptFallIntent(source: Intent?) {
        val id = source?.getStringExtra("fall_alert_id") ?: return
        val pending = fallState.getString("pending", null) ?: return
        if (org.json.JSONObject(pending).getString("id") != id) return
        lockAlert(true)
        if (source.action in listOf("fall.ok","fall.sos")) fallState.edit().putString("action", source.action).apply()
    }
    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        acceptFallIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        acceptFallIntent(intent)
    }
    private fun fallCapabilities(): Map<String, Any> {
        val sm = getSystemService(android.hardware.SensorManager::class.java)
        val accel = FallMonitorService.sensor(sm)
        val nm = getSystemService(android.app.NotificationManager::class.java)
        return with(FallMonitorService) {
            val snap = last
            mapOf(
            "hasAccelerometer" to (accel != null),"accelerometerName" to accel?.name.orEmpty(),
            "accelerometerVendor" to accel?.vendor.orEmpty(),"accelerometerWakeUp" to (accel?.isWakeUpSensor == true),
            "accelerometerFifo" to (accel?.fifoMaxEventCount ?: 0),
            "hasGyroscope" to (sm.getDefaultSensor(android.hardware.Sensor.TYPE_GYROSCOPE) != null),
            "hasRotationVector" to (sm.getDefaultSensor(android.hardware.Sensor.TYPE_ROTATION_VECTOR) != null),
            "hasFrontCamera" to packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_FRONT),
            "notificationsGranted" to androidx.core.app.NotificationManagerCompat.from(this@MainActivity).areNotificationsEnabled(),
            "canUseFullScreenIntent" to (Build.VERSION.SDK_INT<34 || nm.canUseFullScreenIntent()),
            "ignoringBatteryOptimizations" to getSystemService(android.os.PowerManager::class.java).isIgnoringBatteryOptimizations(packageName),
            "serviceRunning" to running,"usingWakeLock" to locked,"sampleCount" to samples,"gapCount" to gaps,
            "maxDeliveryDelayMs" to delayMs,"liveG" to liveG,"lastScore" to snap.score,"lastFeatures" to snap.features.toList(),
            "lastSampleElapsedMs" to sampleMs,"stopped" to fallState.getBoolean("stopped", false),
            "useNeural" to fallState.getBoolean("neural", true))
        }
    }

    private companion object {
        val bounces = BounceCache()
        var nextSessionId = 0L
    }

    private val launchHandler = Handler(Looper.getMainLooper())
    private var activeLaunch: CallLaunchSession? = null

    private fun cancelLaunch() {
        launchHandler.removeCallbacksAndMessages(null)
        activeLaunch?.let {
            it.cancel()
            ReturnService.cancelLaunch(it)
        }
        activeLaunch = null
    }

    private fun dispatchChat(session: CallLaunchSession): Boolean {
        ReturnService.armChatVideoFallback(session)
        if (launchChat(session.expectedNumber, listOf(session.targetPackage)) != null) return true
        cancelLaunch()
        return false
    }

    override fun onResume() {
        super.onResume()
        acceptFallIntent(intent)
        resumed = true
        val session = activeLaunch
        if (session != null && session.onResume(now, ReturnService.instance != null)) {
            blockedUntil = maxOf(blockedUntil, now + 350)
            ReturnService.instance?.trace("bounce candidate id=${session.sessionId}")
            launchHandler.postDelayed({
                if (activeLaunch === session &&
                    session.confirmBounce(resumed && hasWindowFocus(), ReturnService.instance != null)) {
                    bounces.record(session.expectedNumber, now)
                    dispatchChat(session)
                }
            }, 350)
        } else if (!ReturnService.awaitingCallScreen()) {
            ReturnService.arm(null)
            blockedUntil = 0
        }
        fallSensors.foreground(true)
        if (lookupGrantPending) finishLookupPermission()
    }

    override fun onPause() {
        if (cameraController.isInitialized()) cameraController.value.wifi.cancelEnrollment()
        activeLaunch?.onPause()
        voiceInput.finish(null)
        fallVoice.end()
        fallSensors.foreground(false)
        resumed = false
        foregroundGeneration++
        super.onPause()
    }

    private fun dialSavedNumber(number: String, reply: MethodChannel.Result) {
        if (!granted(Manifest.permission.CALL_PHONE)) {
            reply.success("permission")
            return
        }
        try {
            startActivity(Intent(Intent.ACTION_CALL, Uri.fromParts("tel", "+$number", null)))
            reply.success("opened")
        } catch (_: SecurityException) {
            reply.success("permission")
        } catch (_: ActivityNotFoundException) {
            reply.success("unavailable")
        }
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        if (applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE != 0) {
            val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "tapcall/usbShadow")
            channel.setMethodCallHandler { call, reply ->
                if (call.method == "read") reply.success(UsbShadow.forced) else reply.notImplemented()
            }
            UsbShadow.channel = channel
            usbShadow = channel
        }
        io.flutter.plugin.common.EventChannel(engine.dartExecutor.binaryMessenger, "tapcall/fall").setStreamHandler(fallSensors)
        MethodChannel(engine.dartExecutor.binaryMessenger, "tapcall/device").setMethodCallHandler { call, reply ->
            if (call.method.startsWith("cameraLink")) {
                val link = cameraController.value
                when (call.method) {
                    "cameraLinkWifi" -> link.wireless(call.arguments as Map<*, *>)
                    "cameraLinkRequest", "cameraLinkFinish", "cameraLinkCancel",
                    "cameraLinkPair", "cameraLinkAddress", "cameraLinkForget" -> {
                        val ip = call.argument<String>("ip").orEmpty()
                        val label = call.argument<String>("label").orEmpty()
                        Thread {
                            val result = runCatching {
                                when (call.method) {
                                    "cameraLinkRequest" -> return@runCatching link.wifi.request(ip)
                                    "cameraLinkFinish" -> link.wifi.finishEnrollment(label)
                                    "cameraLinkCancel" -> link.wifi.cancelEnrollment(label)
                                    "cameraLinkPair" -> link.wifi.pair(ip)
                                    "cameraLinkForget" -> link.wifi.forget()
                                }
                                link.wifi.address()
                            }.getOrNull()
                            runOnUiThread { reply.success(result) }
                        }.start()
                        return@setMethodCallHandler
                    }
                    "cameraLinkStart" -> link.start(call.arguments as Map<*, *>)
                    "cameraLinkStop" -> link.stop()
                    "cameraLinkDecision" -> link.decide(call.argument<String>("id").orEmpty(),
                        call.argument<String>("number").orEmpty(), call.argument<Boolean>("send") == true)
                    "cameraLinkStatus" -> Unit
                    else -> { reply.notImplemented(); return@setMethodCallHandler }
                }
                reply.success(link.status())
                return@setMethodCallHandler
            }
            when (call.method) {
                "familyCloudConfigured" -> reply.success(
                    resources.getIdentifier("google_app_id", "string", packageName) != 0)
                "messageTestStatus" -> reply.success(MessageTest.status(applicationContext))
                "messageTestSend" -> reply.success(resumed && MessageTest.start(applicationContext,
                    call.argument<String>("number").orEmpty(), call.argument<String>("locale").orEmpty()))
                "phoneCall" -> {
                    val number = call.argument<String>("number").orEmpty()
                    when {
                        !number.matches(Regex("[1-9][0-9]{5,14}")) || pendingPhone != null || !resumed -> reply.success("invalid")
                        granted(Manifest.permission.CALL_PHONE) -> dialSavedNumber(number, reply)
                        else -> {
                            pendingPhone = number to reply
                            requestPermissions(arrayOf(Manifest.permission.CALL_PHONE), 107)
                        }
                    }
                }
                "allowMicrophone" -> {
                    if (granted(Manifest.permission.RECORD_AUDIO)) reply.success(true)
                    else if (microphoneReply != null) reply.success(false)
                    else {
                        microphoneReply = reply
                        requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 106)
                    }
                }
                "speechStatus" -> reply.success(voiceInput.status())
                "listen" -> if (granted(Manifest.permission.RECORD_AUDIO) && !isFinishing) {
                    val args = call.arguments
                    val language = when (args) {
                        is String -> args
                        is Map<*, *> -> args["language"] as? String ?: "en-US"
                        else -> "en-US"
                    }
                    val extended = (args as? Map<*, *>)?.get("extended") == true
                    val speed = (args as? Map<*, *>)?.get("speed") as? String ?: "balanced"
                    voiceInput.listen(language, reply, extended = extended, speed = speed)
                } else reply.success(mapOf("text" to null, "error" to "permission"))
                "cancelListening" -> { voiceInput.finish(null); reply.success(null) }
                "fallCapabilities" -> reply.success(fallCapabilities())
                "pendingFallAlert" -> {
                    val event = fallState.getString("pending", null)?.let { org.json.JSONObject(it) }
                    if (event != null) lockAlert(true)
                    reply.success(event?.let { mapOf("id" to it.getString("id"),"score" to it.getDouble("score"),
                        "deadline" to it.getLong("deadline"),
                        "remaining" to maxOf(0L, it.getLong("deadline") - now),"action" to fallState.getString("action", null),
                        "features" to List(8) { i -> it.getJSONArray("features").getDouble(i) }) })
                }
                "claimFallAlert", "resolveFallAlert" -> {
                    val active = fallState.getString("pending", null)
                    val match = active != null && org.json.JSONObject(active).getString("id") == call.arguments
                    val requestedAction = fallState.getString("action", null)
                    if (match && call.method == "resolveFallAlert") {
                        fallState.edit().remove("action").remove("pending").commit()
                        getSystemService(android.app.NotificationManager::class.java).cancel(FallMonitorService.ALERT)
                        lockAlert(false)
                    }
                    reply.success(if (match) requestedAction ?: "resolved" else null)
                }
                "fallShadowEvents" -> synchronized(FallMonitorService::class.java) {
                    val events = org.json.JSONArray(fallState.getString("shadows","[]"))
                    val ack = call.arguments as? List<*> ?: emptyList<Any>()
                    for (i in events.length() - 1 downTo 0) if (events.getJSONObject(i).getString("id") in ack) events.remove(i)
                    if (ack.isNotEmpty()) fallState.edit().putString("shadows", events.toString()).apply()
                    reply.success(events.toString())
                }
                "startCarriedFallService","updateCarriedFallConfig" -> {
                    val explicit = call.argument<Boolean>("arm") == true
                    if (explicit) fallState.edit().putBoolean("stopped", false).apply()
                    if (!fallState.getBoolean("stopped", false)) {
                        val service = Intent(this, FallMonitorService::class.java)
                            .putExtra("threshold", call.argument<Double>("threshold") ?: 0.8)
                            .putExtra("seconds", call.argument<Int>("seconds") ?: 30)
                            .putExtra("shadow", call.argument<Boolean>("shadow") ?: false)
                            .putExtra("neural", call.argument<Boolean>("neural") ?: true)
                        androidx.core.content.ContextCompat.startForegroundService(this, service)
                    }
                    reply.success(null)
                }
                "stopCarriedFallService" -> { stopService(Intent(this, FallMonitorService::class.java)); reply.success(null) }
                "requestNotifications" -> {
                    if (Build.VERSION.SDK_INT >= 33 && !granted(Manifest.permission.POST_NOTIFICATIONS) &&
                        (!fallState.getBoolean("asked", false) || shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS))) {
                        fallState.edit().putBoolean("asked", true).apply()
                        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 106)
                    } else startActivity(Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
                    reply.success(null)
                }
                "openFullScreenIntentSettings","requestIgnoreBatteryOptimizations","openAppDetailsSettings" -> {
                    val action = when (call.method) {
                        "openFullScreenIntentSettings" -> if (Build.VERSION.SDK_INT >= 34) android.provider.Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT else android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS
                        "requestIgnoreBatteryOptimizations" -> android.provider.Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS
                        else -> android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS
                    }
                    val uri = Uri.parse("package:$packageName")
                    try { startActivity(Intent(action, uri)) } catch (_: ActivityNotFoundException) {
                        startActivity(Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, uri))
                    }
                    reply.success(null)
                }
                "weatherLocation" -> weatherLocation.request(reply)
                "allowFallVoice" -> {
                    if (!fallVoice.available() || micReply != null) reply.success(false)
                    else if (granted(Manifest.permission.RECORD_AUDIO)) reply.success(true)
                    else {
                        micReply = reply
                        requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 105)
                    }
                }
                "listenFallCancel" -> {
                    if (resumed && granted(Manifest.permission.RECORD_AUDIO))
                        fallVoice.listen(call.arguments as? String ?: "en", reply)
                    else reply.success(false)
                }
                "stopFallVoice" -> { fallVoice.end(); reply.success(null) }
                "allowFallCamera" -> {
                    if (granted(Manifest.permission.CAMERA)) reply.success(true)
                    else if (cameraReply != null) reply.success(false)
                    else {
                        cameraReply = reply
                        requestPermissions(arrayOf(Manifest.permission.CAMERA), 104)
                    }
                }
                "allowSms" -> {
                    if (SosSms.permitted(this)) reply.success(true)
                    else if (smsPermissionReply != null) reply.success(false)
                    else {
                        smsPermissionReply = reply
                        requestPermissions(arrayOf(Manifest.permission.SEND_SMS), 102)
                    }
                }
                "permissionStatus" -> reply.success(permissionStatus())
                "appSettings" -> {
                    startActivity(Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.fromParts("package", packageName, null)))
                    reply.success(null)
                }
                "allowLocation" -> {
                    if (granted(Manifest.permission.ACCESS_COARSE_LOCATION)) reply.success(true)
                    else if (locationReply != null) reply.success(false)
                    else {
                        locationReply = reply
                        requestPermissions(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION,
                            Manifest.permission.ACCESS_COARSE_LOCATION), 103)
                    }
                }
                "warmSosLocation" -> if (resumed) sosLocation.value.request(reply, warm = true) else reply.success(null)
                "sosLocation" -> sosLocation.value.request(reply, cacheOnly = call.argument<Boolean>("cacheOnly") == true)
                "scheduleCareTimeout" -> CareAlarm.sync(applicationContext, call.arguments as Map<*, *>) { reply.success(it) }
                "sendCareNotice" -> CareAlarm.send(applicationContext,
                    call.argument<List<String>>("numbers").orEmpty(), call.argument<String>("message").orEmpty(),
                    call.argument<Boolean>("live") == true) { reply.success(it) }
                "sendSosSms" -> {
                    SosSms.submit(applicationContext, call.argument<String>("number").orEmpty(), call.argument<String>("message").orEmpty()) { status ->
                        if (status == "failed") reply.error("sms_failed", "SMS submission failed", null)
                        else reply.success(status)
                    }
                }
                else -> tools.handle(call, reply)
            }
        }
        MethodChannel(engine.dartExecutor.binaryMessenger, "tapcall/whatsapp").setMethodCallHandler { call, reply ->
            when (call.method) {
                "allowLookup" -> {
                    if (hasVideoPermissions()) reply.success(true)
                    else if (permissionReply != null) reply.success(false)
                    else {
                        permissionReply = reply
                        requestPermissions(videoPermissions, 100)
                    }
                }
                "video", "chat" -> {
                    val args = call.arguments as? Map<*, *>
                    val number = (call.arguments as? String ?: args?.get("number") as? String)
                        ?.let(::internationalDigits)
                    Log.d("TapCallCall", "start method=${call.method} resumed=$resumed cooldown=${now < blockedUntil}")
                    val complete: (String) -> Unit = { outcome ->
                        Log.d("TapCallCall", "result=$outcome")
                        reply.success(outcome)
                    }
                    if (number == null || !Regex("[1-9][0-9]{5,14}").matches(number)) complete("invalid")
                    else if (!resumed || now < blockedUntil) complete("ignored")
                    else {
                        cancelLaunch()
                        if (call.method == "chat") complete(if (launchChat(number) != null) "opened" else chatFailure())
                        else startVideo(number, args?.get("name") as? String, complete)
                    }
                }
                else -> reply.notImplemented()
            }
        }
    }

    private fun clientInstalled() = clients.any { client ->
        try {
            packageManager.getApplicationInfo(client, 0).enabled
        } catch (_: PackageManager.NameNotFoundException) {
            false
        }
    }

    private fun chatFailure() = if (clientInstalled()) "unavailable" else "missing"

    private fun granted(permission: String) = checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    private fun permissionStatus() = mapOf(
        "microphone" to granted(Manifest.permission.RECORD_AUDIO),
        "contacts" to granted(Manifest.permission.READ_CONTACTS),
        "phone" to granted(Manifest.permission.CALL_PHONE),
        "sms" to SosSms.permitted(this),
        "location" to granted(Manifest.permission.ACCESS_COARSE_LOCATION),
        "nearby" to if (Build.VERSION.SDK_INT >= 31) {
            granted(Manifest.permission.BLUETOOTH_SCAN) && granted(Manifest.permission.BLUETOOTH_CONNECT)
        } else granted(Manifest.permission.ACCESS_FINE_LOCATION),
        "callNotifications" to (CallNotificationService.instance != null || CallNotificationService.isEnabled(this)),
        "buttons" to (BoardCallService.instance != null),
        "return" to (ReturnService.instance != null)
    )

    private fun hasVideoPermissions() = Build.VERSION.SDK_INT < 23 ||
        videoPermissions.all { checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        if (code == 107) {
            val request = pendingPhone
            pendingPhone = null
            request?.let { (number, reply) -> dialSavedNumber(number, reply) }
        }
        if (code == 106) {
            microphoneReply?.success(granted(Manifest.permission.RECORD_AUDIO))
            microphoneReply = null
        }
        if (code == 105) {
            micReply?.success(granted(Manifest.permission.RECORD_AUDIO))
            micReply = null
        }
        if (code == 104) {
            cameraReply?.success(granted(Manifest.permission.CAMERA))
            cameraReply = null
        }
        if (code == 103) {
            locationReply?.success(granted(Manifest.permission.ACCESS_COARSE_LOCATION))
            locationReply = null
        }
        if (code == 102) {
            smsPermissionReply?.success(SosSms.permitted(this))
            smsPermissionReply = null
        }
        if (code == 101) weatherLocation.locate()
        if (code == 100) {
            // Dart immediately retries video on grant. Resume before acknowledging it.
            if (resumed || !hasVideoPermissions()) finishLookupPermission()
            else lookupGrantPending = true
        }
    }

    private fun finishLookupPermission() {
        lookupGrantPending = false
        val reply = permissionReply
        permissionReply = null
        reply?.success(hasVideoPermissions())
    }

    private fun startVideo(number: String, name: String?, complete: (String) -> Unit) {
        if (!hasVideoPermissions()) {
            complete(if (clientInstalled()) "permission" else "missing")
            return
        }
        val generation = foregroundGeneration
        lookup.execute {
            val shortcut = try {
                findVideoShortcut(number)
            } catch (error: RuntimeException) {
                Log.d("TapCallCall", "shortcut query failed type=${error.javaClass.simpleName}")
                null
            }
            runOnUiThread {
                if (!resumed || generation != foregroundGeneration || now < blockedUntil || isFinishing || isDestroyed) {
                    complete("ignored")
                    return@runOnUiThread
                }
                if (shortcut != null) {
                    val names = listOfNotNull(shortcut.displayName, name)
                        .map { it.trim() }.filter { it.isNotEmpty() }.toSet()
                    val adaptive = bounces.preferChat(number, now, ReturnService.instance != null)
                    val session = CallLaunchSession(++nextSessionId, shortcut.client, number, names, now, adaptive)
                    activeLaunch = session
                    if (adaptive) {
                        complete(if (dispatchChat(session)) "opened" else chatFailure())
                        return@runOnUiThread
                    }
                    val intent = Intent(Intent.ACTION_VIEW).setDataAndType(shortcut.uri, shortcut.mime)
                        .setPackage(shortcut.client)
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    if (launch(intent)) {
                        ReturnService.armVideo(session)
                        complete("opened")
                        return@runOnUiThread
                    }
                }
                cancelLaunch()
                complete(if (clientInstalled()) "manual" else "missing")
            }
        }
    }

    private fun findVideoShortcut(number: String): Shortcut? {
        var best: Shortcut? = null
        var scanned = 0
        var matched = 0
        contentResolver.query(
            Data.CONTENT_URI, arrayOf(Data._ID, Data.DATA1, RawContacts.ACCOUNT_TYPE, Data.MIMETYPE, Data.DISPLAY_NAME),
            "${Data.MIMETYPE} IN (?, ?) AND ${Data.CONTACT_ID} IS NOT NULL", videoTypes.toTypedArray(), "${Data._ID} DESC"
        )?.use { rows ->
            while (rows.moveToNext()) {
                scanned++
                val identity = rows.getString(1)?.removeSuffix("@s.whatsapp.net") ?: continue
                if (internationalDigits(identity) != number) continue
                val client = rows.getString(2)
                if (client !in clients || rows.getString(3) != "vnd.android.cursor.item/vnd.$client.video.call") continue
                matched++
                if (best == null) {
                    best = Shortcut(ContentUris.withAppendedId(Data.CONTENT_URI, rows.getLong(0)),
                        client, rows.getString(3), rows.getString(4))
                }
            }
        }
        Log.d("TapCallCall", "shortcut found=${best != null} rows=$scanned numberMatches=$matched")
        return best
    }

    private fun launchChat(number: String, candidates: List<String> = clients): String? {
        for (client in candidates) {
            for (link in listOf("whatsapp://send?phone=$number", "https://wa.me/$number")) {
                val intent = Intent(Intent.ACTION_VIEW, Uri.parse(link)).setPackage(client)
                if (launch(intent)) {
                    Log.d("TapCallCall", "chat dispatched client=$client scheme=${intent.scheme}")
                    return client
                }
            }
        }
        return null
    }

    private fun launch(intent: Intent): Boolean {
        return try {
            startActivity(intent)
            blockedUntil = now + 1500
            true
        }
        catch (_: ActivityNotFoundException) {
            Log.d("TapCallCall", "launch failed reason=no_handler scheme=${intent.scheme}")
            false
        }
        catch (error: SecurityException) {
            // Android messages can contain the contact URI or the full chat link.
            val message = error.message.orEmpty()
            val permissions = Regex("""\b(?:[A-Za-z_]+\.)+permission\.[A-Za-z_]+\b""")
                .findAll(message).map { it.value }.distinct().joinToString(",")
            val detail = permissions.ifEmpty {
                if (message.contains("not exported", ignoreCase = true)) "not exported" else "unspecified"
            }
            Log.d("TapCallCall", "launch failed reason=security scheme=${intent.scheme} detail=$detail")
            false
        }
    }

    private var usbShadow: MethodChannel? = null
    override fun onDestroy() {
        if (cameraController.isInitialized()) cameraController.value.close()
        if (UsbShadow.channel === usbShadow) UsbShadow.channel = null
        usbShadow?.setMethodCallHandler(null)
        cancelLaunch()
        if (sosLocation.isInitialized()) sosLocation.value.close()
        locationReply?.success(false)
        locationReply = null
        weatherLocation.finish(null)
        smsPermissionReply?.success(false)
        smsPermissionReply = null
        voiceInput.finish(null)
        pendingPhone?.second?.success("unavailable")
        pendingPhone = null
        microphoneReply?.success(false)
        microphoneReply = null
        fallSensors.onCancel(null)
        cameraReply?.success(false)
        cameraReply = null
        fallVoice.end()
        micReply?.success(false)
        micReply = null
        tools.close()
        lookup.shutdown()
        permissionReply?.success(false)
        permissionReply = null
        super.onDestroy()
    }
}
