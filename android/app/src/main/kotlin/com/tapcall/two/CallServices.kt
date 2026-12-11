package com.tapcall.two

import android.accessibilityservice.AccessibilityService
import android.app.Notification
import android.app.PendingIntent
import android.content.Intent
import android.media.AudioManager
import android.util.Log
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import java.util.ArrayDeque

private val clients = setOf("com.whatsapp", "com.whatsapp.w4b")

// Compare complete international identities, never a local-number suffix.
internal fun internationalDigits(value: String): String? {
    val digits = StringBuilder()
    for ((index, c) in value.trim().withIndex()) {
        val digit = c.digitToIntOrNull()
        when {
            digit != null -> digits.append(digit)
            c == '+' && index == 0 -> Unit
            c.isWhitespace() || c in "().-\u200e\u200f" -> Unit
            else -> return null
        }
    }
    return digits.toString().removePrefix("00").takeIf { it.isNotEmpty() }
}

internal fun matchesRecipient(values: List<String>, number: String): Boolean {
    val numbers = values.mapNotNull(::internationalDigits)
    return numbers.isNotEmpty() && numbers.all { it == number }
}

internal fun ownedIncomingActions(owner: String, answerCreator: String?, declineCreator: String?) =
    owner in clients && answerCreator == owner && declineCreator == owner

// Prefer call-specific resource IDs. A chat message containing "end call"
// must never count as a control or cause its parent row to be activated.
private class Control(val ids: Set<String>, val labels: Set<String>) {
    fun matches(node: AccessibilityNodeInfo): Boolean {
        if (node.viewIdResourceName?.substringAfterLast('/') in ids) return true
        val description = node.contentDescription?.toString()?.trim()?.lowercase()
        val button = node.className?.endsWith("Button") == true
        if (description in labels && (node.isClickable || button)) return true
        return button && node.text?.toString()?.trim()?.lowercase() in labels
    }
}

private val hangup = Control(setOf("end_call_btn", "end_call_button", "end_call"),
    setOf("end call", "leave call", "離開通話", "离开通话", "hang up", "結束通話", "结束通话", "掛斷", "挂断"))
private val answer = Control(setOf("accept_call", "accept_call_button", "accept_call_btn"),
    setOf("answer call", "accept call", "answer", "接聽", "接听"))
private val decline = Control(setOf("reject_call", "decline_call_button", "reject_call_btn"),
    setOf("decline call", "reject call", "decline", "拒接", "拒絕來電", "拒绝来电"))
private val postCall = Control(setOf("entry", "conversation_entry", "conversations_row_contact_name", "call_again", "redial"),
    setOf("redial", "call again", "再次致電", "重拨", "重撥"))

private fun find(root: AccessibilityNodeInfo, vararg controls: Control): AccessibilityNodeInfo? {
    val queue = ArrayDeque<AccessibilityNodeInfo>()
    queue.add(root)
    var inspected = 0
    while (queue.isNotEmpty() && inspected++ < 500) {
        val node = queue.removeFirst()
        if (node.isVisibleToUser && controls.any { it.matches(node) }) return node
        for (index in 0 until node.childCount) node.getChild(index)?.let(queue::add)
    }
    return null
}

class ReturnService : AccessibilityService() {
    companion object {
        var instance: ReturnService? = null
            private set
        private var client: String? = null
        private var seenCall = false
        private var armedAt = 0L

        private val expiryHandler = Handler(Looper.getMainLooper())
        private val expire = Runnable { arm(null) }
        private var directVideoLaunch = false

        // The shortcut trampoline can briefly reveal TapCall before the call UI exists.
        fun awaitingCallScreen() = directVideoLaunch && client != null && !seenCall &&
            SystemClock.elapsedRealtime() - armedAt < 2500

        fun arm(target: String?, directVideo: Boolean = false) {
            directVideoLaunch = directVideo
            expiryHandler.removeCallbacks(expire)
            if (target != null) expiryHandler.postDelayed(expire, 60_000)
            client = target
            seenCall = false
            armedAt = SystemClock.elapsedRealtime()
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    override fun onServiceConnected() { instance = this }

    private var confirming = false
    private var checksLeft = 0
    private val confirm: Runnable = object : Runnable {
        override fun run() {
            confirming = false
            val root = currentWindow()
            if (seenCall && root != null && find(root, hangup) == null && find(root, postCall) != null) {
                val audio = getSystemService(AUDIO_SERVICE) as AudioManager
                if (audio.mode == AudioManager.MODE_NORMAL) {
                    arm(null)
                    try {
                        startActivity(Intent(this@ReturnService, MainActivity::class.java)
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP))
                    } catch (_: SecurityException) {
                        Log.d("TapCallCall", "Return blocked")
                    } catch (_: android.content.ActivityNotFoundException) {
                        Log.d("TapCallCall", "Return activity unavailable")
                    }
                } else if (--checksLeft > 0) {
                    confirming = true
                    handler.postDelayed(this, 1000)
                }
            }
        }
    }

    private fun currentWindow(): AccessibilityNodeInfo? {
        val target = client ?: return null
        return rootInActiveWindow?.takeIf { it.packageName?.toString() == target }
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent) {
        if (client == null || event.packageName?.toString() != client) return
        if (!seenCall && SystemClock.elapsedRealtime() - armedAt > 60000) {
            arm(null)
            return
        }
        val root = currentWindow() ?: return
        if (find(root, hangup) != null) {
            if (!seenCall) Log.d("TapCallCall", "call screen observed")
            handler.removeCallbacks(confirm)
            confirming = false
            if (!seenCall) {
                expiryHandler.removeCallbacks(expire)
                expiryHandler.postDelayed(expire, 12 * 60 * 60 * 1000L)
            }
            seenCall = true
        } else if (seenCall && !confirming && find(root, postCall) != null) {
            // Android may release call audio after the last WhatsApp window event.
            // Each check re-reads the active window and the current audio mode.
            confirming = true
            checksLeft = 5
            handler.postDelayed(confirm, 700)
        }
    }

    override fun onInterrupt() {
        confirming = false
        handler.removeCallbacks(confirm)
        arm(null)
    }

    override fun onDestroy() {
        instance = null
        onInterrupt()
        super.onDestroy()
    }
}

class BoardCallService : AccessibilityService() {
    companion object {
        var instance: BoardCallService? = null
            private set
    }

    override fun onServiceConnected() {
        instance = this
    }
    override fun onDestroy() {
        instance = null
        super.onDestroy()
    }
    private data class CallAction(val intent: PendingIntent, val control: Control)
    private data class Incoming(
        val owner: String,
        val accept: CallAction,
        val reject: CallAction,
        val expires: Long
    )
    private var incoming: Incoming? = null

    @Suppress("DEPRECATION")
    private fun notificationAction(notification: Notification, key: String, control: Control): CallAction? {
        val actions = notification.actions.orEmpty()
        val intent = notification.extras.getParcelable<PendingIntent>(key)
            ?: actions.singleOrNull { it.title?.toString()?.trim()?.lowercase() in control.labels }?.actionIntent
            ?: return null
        // CallStyle can label its Answer button "Video" or use a localized title.
        val titles = actions.filter { it.actionIntent == intent }
            .mapNotNull { it.title?.toString()?.trim()?.lowercase()?.takeIf(String::isNotEmpty) }
        return CallAction(intent, Control(control.ids, control.labels + titles))
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent) {
        if (event.eventType != AccessibilityEvent.TYPE_NOTIFICATION_STATE_CHANGED) return
        val owner = event.packageName?.toString() ?: return
        if (owner !in clients) return
        val notification = event.parcelableData as? Notification ?: return
        if (notification.category != Notification.CATEGORY_CALL) return
        val pickUp = notificationAction(notification, Notification.EXTRA_ANSWER_INTENT, answer)
        val reject = notificationAction(notification, Notification.EXTRA_DECLINE_INTENT, decline)
        incoming = if (pickUp != null && reject != null && pickUp.intent != reject.intent &&
            ownedIncomingActions(owner, pickUp.intent.creatorPackage, reject.intent.creatorPackage)) {
            Incoming(owner, pickUp, reject, SystemClock.elapsedRealtime() + 60_000)
        } else null
    }

    override fun onInterrupt() { incoming = null }

    private fun pressInClient(root: AccessibilityNodeInfo, accept: Boolean, allowHangup: Boolean): Boolean {
        if (root.packageName?.toString() !in clients) return false
        var node = when {
            accept -> find(root, answer)
            allowHangup -> find(root, decline, hangup)
            else -> find(root, decline)
        }
        while (node != null && node.packageName == root.packageName) {
            if (node.isClickable && node.isEnabled) return node.performAction(AccessibilityNodeInfo.ACTION_CLICK)
            node = node.parent
        }
        return false
    }

    private fun visibleIncoming(root: AccessibilityNodeInfo, call: Incoming): Boolean {
        val label = try {
            packageManager.getApplicationLabel(packageManager.getApplicationInfo(call.owner, 0)).toString()
        } catch (_: android.content.pm.PackageManager.NameNotFoundException) {
            return false
        }
        return root.findAccessibilityNodeInfosByViewId("android:id/app_name_text").any { header ->
            if (!header.isVisibleToUser || header.text?.toString() != label) return@any false
            var scope = header.parent
            while (scope != null) {
                when (scope.viewIdResourceName) {
                    "android:id/status_bar_latest_event_content",
                    "com.android.systemui:id/expandableNotificationRow" ->
                        return@any find(scope, call.accept.control) != null && find(scope, call.reject.control) != null
                }
                scope = scope.parent
            }
            false
        }
    }

    fun press(accept: Boolean): Boolean {
        rootInActiveWindow?.let { if (pressInClient(it, accept, true)) return true }
        for (window in windows) {
            val root = window.root ?: continue
            if (pressInClient(root, accept, false)) return true
            if (root.packageName != "com.android.systemui") continue
            val call = incoming ?: continue
            if (SystemClock.elapsedRealtime() >= call.expires) continue
            // Verify the rendered notification row, then invoke the original
            // WhatsApp action. Never perform a click on a SystemUI node.
            if (!visibleIncoming(root, call)) continue
            incoming = null
            return try {
                (if (accept) call.accept else call.reject).intent.send()
                true
            } catch (_: PendingIntent.CanceledException) { false }
        }
        return false
    }
}
