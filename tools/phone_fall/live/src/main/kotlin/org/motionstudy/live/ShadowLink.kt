package org.motionstudy.live

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.content.pm.PackageManager
import android.os.*

/** The Mac is the only source of truth. Acknowledgements carry a revision to
 * prevent a late reply to an older command from confirming a new selection. */
internal class ShadowLink(private val context: Context) : ServiceConnection {
    var status = 0 // waiting, synced, companion only, unavailable, pre-existing alert
        private set
    var silent = true
        private set
    private var bound = false
    private var revision = 0
    private var remote: Messenger? = null
    private val main = Handler(Looper.getMainLooper())
    private val timeout = Runnable { if (status == 0) status = 3 }
    private val reply = Messenger(object : Handler(Looper.getMainLooper()) {
        override fun handleMessage(msg: Message) {
            if (remote == null || msg.arg2 != revision || msg.arg1 != (if (silent) 1 else 0)) return
            main.removeCallbacks(timeout)
            status = if (msg.what == 1 || msg.what == 4) msg.what else 3
        }
    })

    fun select(value: Boolean) {
        silent = value
        revision++
        status = 0
        main.removeCallbacks(timeout)
        main.postDelayed(timeout,3000)
        if (bound) {
            send()
            return
        }
        val manager = context.packageManager
        val installed = listOf("com.tapcall", "com.tapcall.two").filter {
            try { manager.getApplicationInfo(it,0).enabled }
            catch (_: PackageManager.NameNotFoundException) { false }
        }
        if (installed.isEmpty()) { status = 2; return }
        // Never report a global success when a second installed monitor can disagree.
        val app = installed.singleOrNull()
        if (app == null || manager.checkSignatures(context.packageName,app) != PackageManager.SIGNATURE_MATCH) {
            status = 3
            return
        }
        val intent = Intent("org.motionstudy.live.SHADOW").setPackage(app)
        bound = try { context.bindService(intent,this,Context.BIND_AUTO_CREATE) }
                catch (_: SecurityException) { false }
        if (!bound) status = 3
    }

    private fun send() {
        val target = remote ?: return
        val command = Message.obtain(null,1,if (silent) 1 else 0,revision)
        command.replyTo = reply
        try { target.send(command) }
        catch (_: RemoteException) { status = 3 }
    }

    override fun onServiceConnected(name: ComponentName, binder: IBinder) {
        if (!bound) return
        remote = Messenger(binder)
        send()
    }

    override fun onServiceDisconnected(name: ComponentName) {
        remote = null
        status = 3
    }

    override fun onBindingDied(name: ComponentName) { close(); status = 3 }
    override fun onNullBinding(name: ComponentName) { close(); status = 3 }

    fun close() {
        main.removeCallbacks(timeout)
        if (bound) context.unbindService(this)
        bound = false
        remote = null
        revision++
    }
}
