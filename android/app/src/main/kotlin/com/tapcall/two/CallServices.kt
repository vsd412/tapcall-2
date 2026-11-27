package com.tapcall.two

import android.accessibilityservice.AccessibilityService
import android.content.Intent
import android.media.AudioManager
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import java.util.ArrayDeque

private val clients = setOf("com.whatsapp", "com.whatsapp.w4b")

// Prefer call-specific resource IDs. A chat message containing "end call"
// must never count as a control or cause its parent row to be activated.
private class Control(val ids: Set<String>, val labels: Set<String>) {
    fun matches(node: AccessibilityNodeInfo): Boolean {
        if (node.viewIdResourceName?.substringAfterLast('/') in ids) return true
        val description = node.contentDescription?.toString()?.trim()?.lowercase()
        if (description in labels && (node.isClickable || node.className?.endsWith("Button") == true)) return true
        return node.className?.endsWith("Button") == true && node.text?.toString()?.trim()?.lowercase() in labels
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
        private var client: String? = null
        private var seenCall = false
        private var armedAt = 0L

        fun arm(target: String?) {
            client = target
            seenCall = false
            armedAt = SystemClock.elapsedRealtime()
        }
    }

    private val handler = Handler(Looper.getMainLooper())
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
                    startActivity(Intent(this@ReturnService, MainActivity::class.java)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP))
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
            handler.removeCallbacks(confirm)
            confirming = false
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
        onInterrupt()
        super.onDestroy()
    }
}

class BoardCallService : AccessibilityService() {
    companion object {
        var instance: BoardCallService? = null
            private set
    }

    override fun onServiceConnected() { instance = this }
    override fun onDestroy() {
        instance = null
        super.onDestroy()
    }
    override fun onAccessibilityEvent(event: AccessibilityEvent) {}
    override fun onInterrupt() {}

    fun press(accept: Boolean): Boolean {
        val root = rootInActiveWindow ?: return false
        if (root.packageName?.toString() !in clients) return false
        var node = if (accept) find(root, answer) else find(root, decline, hangup)
        while (node != null) {
            if (node.isClickable && node.isEnabled) return node.performAction(AccessibilityNodeInfo.ACTION_CLICK)
            node = node.parent
        }
        return false
    }
}
