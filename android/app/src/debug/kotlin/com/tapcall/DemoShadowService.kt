package com.tapcall

import android.app.Service
import android.content.Intent
import android.os.*

/** Only the paired, same-signed companion can set the existing test preference.
 * This service cannot arm monitoring, acknowledge alerts or initiate outreach. */
class DemoShadowService : Service() {
    private val receiver = Messenger(object : Handler(Looper.getMainLooper()) {
        override fun handleMessage(msg: Message) {
            if (msg.what != 1 || msg.arg1 !in 0..1 ||
                packageManager.getPackagesForUid(msg.sendingUid)?.contains("org.motionstudy.live") != true) return
            val value = msg.arg1 == 1
            val state = FallMonitorService.prefs(this@DemoShadowService)
            val prefs = getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE)
            // Persist the same flag read at app startup and by the running sensor.
            val stored = state.edit().putBoolean("shadow",value).commit() &&
                prefs.edit().putBoolean("flutter.fall.shadow",value).commit()
            UsbShadow.forced = value
            val status = when {
                !stored -> 3
                state.contains("pending") -> 4
                else -> 1
            }
            try { msg.replyTo?.send(Message.obtain(null,status,msg.arg1,msg.arg2)) }
            catch (_: RemoteException) { /* The client has left. */ }
        }
    })

    override fun onBind(intent: Intent) = receiver.binder

    override fun onUnbind(intent: Intent): Boolean {
        UsbShadow.forced = null
        return false
    }
}
