package com.tapcall.two

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.ContentUris
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.provider.ContactsContract.Contacts
import android.provider.ContactsContract.RawContacts
import android.provider.ContactsContract.Data
import android.provider.ContactsContract.PhoneLookup
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val weatherLocation by lazy { WeatherLocation(this) }
    private val sosLocation = lazy { SosLocation(applicationContext) }
    private var locationReply: MethodChannel.Result? = null
    private val tools by lazy { DeviceTools(this) }
    private data class Shortcut(val uri: Uri, val client: String, val mime: String)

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

    override fun onResume() {
        super.onResume()
        if (!ReturnService.awaitingCallScreen()) {
            ReturnService.instance?.cancelVideo()
            ReturnService.arm(null)
            blockedUntil = 0
        }
        resumed = true
        if (lookupGrantPending) finishLookupPermission()
    }

    override fun onPause() {
        resumed = false
        foregroundGeneration++
        super.onPause()
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "tapcall/device").setMethodCallHandler { call, reply ->
            when (call.method) {
                "contactPhoto" -> lookup.execute {
                    val bytes = try {
                        contactPhoto(call.arguments as? String)
                    } catch (_: Exception) { null }
                    runOnUiThread { reply.success(bytes) }
                }
                "weatherLocation" -> weatherLocation.request(reply)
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
                "sosLocation" -> sosLocation.value.request(reply)
                "openSosDraft" -> {
                    val number = call.argument<String>("number").orEmpty()
                    val message = call.argument<String>("message").orEmpty()
                    val uri = Uri.Builder().scheme("https").authority("wa.me").appendPath(number)
                        .appendQueryParameter("text", message).build()
                    reply.success(resumed && Regex("[1-9][0-9]{5,14}").matches(number) &&
                        clients.any { client ->
                            try {
                                startActivity(Intent(Intent.ACTION_VIEW, uri).setPackage(client))
                                true
                            } catch (_: ActivityNotFoundException) { false }
                        })
                }
                "sendSosSms" -> {
                    SosSms.submit(applicationContext, call.argument<String>("number").orEmpty(), call.argument<String>("message").orEmpty())
                    reply.success(null)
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
                    val number = (call.arguments as? String)?.let(::internationalDigits)
                    Log.d("TapCallCall", "start method=${call.method} resumed=$resumed cooldown=${now < blockedUntil}")
                    val complete: (String) -> Unit = { outcome ->
                        Log.d("TapCallCall", "result=$outcome")
                        reply.success(outcome)
                    }
                    if (number == null || !Regex("[1-9][0-9]{5,14}").matches(number)) complete("invalid")
                    else if (!resumed || now < blockedUntil) complete("ignored")
                    else if (call.method == "chat") complete(if (launchChat(number) != null) "opened" else chatFailure())
                    else startVideo(number, complete)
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
        "contacts" to granted(Manifest.permission.READ_CONTACTS),
        "phone" to granted(Manifest.permission.CALL_PHONE),
        "sms" to SosSms.permitted(this),
        "location" to granted(Manifest.permission.ACCESS_COARSE_LOCATION),
        "nearby" to if (Build.VERSION.SDK_INT >= 31) {
            granted(Manifest.permission.BLUETOOTH_SCAN) && granted(Manifest.permission.BLUETOOTH_CONNECT)
        } else granted(Manifest.permission.ACCESS_FINE_LOCATION),
        "buttons" to (BoardCallService.instance != null),
        "return" to (ReturnService.instance != null)
    )

    private fun hasVideoPermissions() = Build.VERSION.SDK_INT < 23 ||
        videoPermissions.all { checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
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

    private fun startVideo(number: String, complete: (String) -> Unit) {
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
            val names = contactNames(number)
            runOnUiThread {
                if (!resumed || generation != foregroundGeneration || now < blockedUntil || isFinishing || isDestroyed) {
                    complete("ignored")
                    return@runOnUiThread
                }
                if (shortcut != null) {
                    val intent = Intent(Intent.ACTION_VIEW).setDataAndType(shortcut.uri, shortcut.mime)
                        .setPackage(shortcut.client)
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    if (launch(intent, directVideo = true)) {
                        Log.d("TapCallCall", "shortcut dispatched")
                        complete("opened")
                        return@runOnUiThread
                    }
                }
                val service = ReturnService.instance
                Log.d("TapCallCall", "chat fallback serviceBound=${service != null}")
                if (service == null) {
                    complete(if (clientInstalled()) "manual" else "missing")
                    return@runOnUiThread
                }
                val client = launchChat(number, shortcut?.client?.let(::listOf) ?: clients)
                if (client == null) complete(chatFailure())
                else service.awaitVideo(client, number, names) { opened ->
                    complete(if (opened) "opened" else "manual")
                }
            }
        }
    }

    private fun contactPhoto(number: String?): ByteArray? {
        if (number.isNullOrEmpty() || !granted(Manifest.permission.READ_CONTACTS)) return null
        for (phone in listOf("+$number", number)) {
            val uri = Uri.withAppendedPath(PhoneLookup.CONTENT_FILTER_URI, Uri.encode(phone))
            contentResolver.query(uri, arrayOf(PhoneLookup._ID), null, null, null)?.use { rows ->
                while (rows.moveToNext()) {
                    val contact = ContentUris.withAppendedId(Contacts.CONTENT_URI, rows.getLong(0))
                    contactThumbnail(contact)?.let { return it }
                }
            }
        }
        return null
    }

    private fun contactThumbnail(contact: Uri): ByteArray? {
        // Android falls back to the thumbnail when the high-resolution file is absent.
        fun open() = Contacts.openContactPhotoInputStream(contentResolver, contact, true)
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        open()?.use { BitmapFactory.decodeStream(it, null, options) }
        if (options.outWidth <= 0 || options.outHeight <= 0) return null
        val longest = maxOf(options.outWidth, options.outHeight)
        options.inJustDecodeBounds = false
        options.inSampleSize = 1
        while (longest.toLong() > 512L * options.inSampleSize) {
            options.inSampleSize *= 2
        }
        val bitmap = open()?.use { BitmapFactory.decodeStream(it, null, options) } ?: return null
        return try {
            val out = ByteArrayOutputStream()
            if (bitmap.compress(Bitmap.CompressFormat.JPEG, 82, out) && out.size() <= 512 * 1024)
                out.toByteArray() else null
        } finally {
            bitmap.recycle()
        }
    }

    private fun contactNames(number: String): Set<String> {
        // A saved chat may display the Android contact name instead of the number.
        return try {
            val uri = Uri.withAppendedPath(PhoneLookup.CONTENT_FILTER_URI, Uri.encode("+$number"))
            contentResolver.query(uri, arrayOf(PhoneLookup.DISPLAY_NAME, PhoneLookup.NORMALIZED_NUMBER, PhoneLookup.NUMBER),
                null, null, null)?.use { rows ->
                buildSet {
                    while (rows.moveToNext()) {
                        val phone = rows.getString(1) ?: rows.getString(2) ?: continue
                        if (internationalDigits(phone) != number) continue
                        rows.getString(0)?.trim()?.takeIf { it.isNotEmpty() }?.let(::add)
                    }
                }
            }.orEmpty()
        } catch (error: RuntimeException) {
            Log.d("TapCallCall", "name query failed type=${error.javaClass.simpleName}")
            emptySet()
        }
    }

    private fun findVideoShortcut(number: String): Shortcut? {
        var best: Shortcut? = null
        var scanned = 0
        var matched = 0
        contentResolver.query(
            Data.CONTENT_URI, arrayOf(Data._ID, Data.DATA1, RawContacts.ACCOUNT_TYPE, Data.MIMETYPE),
            "${Data.MIMETYPE} IN (?, ?)", videoTypes.toTypedArray(), "${Data._ID} ASC"
        )?.use { rows ->
            while (rows.moveToNext()) {
                scanned++
                val identity = rows.getString(1)?.removeSuffix("@s.whatsapp.net") ?: continue
                if (internationalDigits(identity) != number) continue
                matched++
                val client = rows.getString(2)
                if (client !in clients) continue
                val candidate = Shortcut(ContentUris.withAppendedId(Data.CONTENT_URI, rows.getLong(0)),
                    client, rows.getString(3))
                if (client == clients.first()) {
                    best = candidate
                    break
                }
                if (best == null) best = candidate
            }
        }
        Log.d("TapCallCall", "shortcut found=${best != null} rows=$scanned numberMatches=$matched")
        return best
    }

    private fun launchChat(number: String, candidates: List<String> = clients): String? {
        for (client in candidates) {
            for (link in listOf("https://wa.me/$number", "whatsapp://send?phone=$number")) {
                val intent = Intent(Intent.ACTION_VIEW, Uri.parse(link)).setPackage(client)
                if (launch(intent)) {
                    Log.d("TapCallCall", "chat dispatched client=$client scheme=${intent.scheme}")
                    return client
                }
            }
        }
        return null
    }

    private fun launch(intent: Intent, directVideo: Boolean = false): Boolean {
        return try {
            startActivity(intent)
            ReturnService.arm(intent.`package`, directVideo)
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

    override fun onDestroy() {
        ReturnService.instance?.cancelVideo()
        if (sosLocation.isInitialized()) sosLocation.value.close()
        locationReply?.success(false)
        locationReply = null
        weatherLocation.finish(null)
        smsPermissionReply?.success(false)
        smsPermissionReply = null
        tools.close()
        lookup.shutdown()
        permissionReply?.success(false)
        permissionReply = null
        super.onDestroy()
    }
}
