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

private val embeddedNumber = Regex("""\+?\p{Nd}(?:[\s\p{Zs}().\-\u200e\u200f]*\p{Nd}){5,}""")

internal fun matchesRecipient(values: List<String>, number: String): Boolean {
    val numbers = values.flatMap { text ->
        embeddedNumber.findAll(text).mapNotNull { internationalDigits(it.value) }
    }
    return numbers.isNotEmpty() && numbers.all { it == number }
}

internal data class PendingConfirm(val target: String, val number: String, val names: Set<String>, val deadline: Long)

internal data class DialogButton(
    val labels: List<String>,
    val visible: Boolean,
    val enabled: Boolean,
    val clickable: Boolean
)

private val videoLabels = setOf(
    "视频通话", "开始视频通话", "发起视频通话", "视频",
    "視像通話", "視訊通話", "開始視像通話", "開始視訊通話",
    "發起視像通話", "發起視訊通話", "視像", "視訊",
    "video call", "start video call", "video"
)
private val videoPhrase = Regex("""\bvideo\s+call\b|视频通话|視像通話|視訊通話""")
private val englishVideo = Regex("""\bvideo\b""")
private val englishCall = Regex("""\bcall\b""")

// Generic prompt words alone must not identify contacts named "Start" or "Video".
private val promptWords = Regex(
    """\b(?:start|video|call)\b|开始|開始|发起|發起|视频|視像|視訊|通话|通話""",
    RegexOption.IGNORE_CASE
)

private fun namedRecipient(texts: List<String>, names: Set<String>) = names.any { raw ->
    val name = raw.trim()
    if (name.isEmpty()) return@any false
    val pattern = Regex("(?<![A-Za-z0-9])" + Regex.escape(name) + "(?![A-Za-z0-9])", RegexOption.IGNORE_CASE)
    texts.any { text ->
        pattern.findAll(text).any { match ->
            promptWords.findAll(text).none { match.range.first in it.range }
        }
    }
}

// Return the index in this window's button list. Never combine evidence across windows.
internal fun videoConfirmIndex(
    pending: PendingConfirm, owner: String?, texts: List<String>, buttons: List<DialogButton>,
    hasInput: Boolean, hasHangup: Boolean
): Int? {
    if (owner != pending.target || owner !in clients || hasInput || hasHangup) return null
    val body = texts.joinToString(" ").lowercase()
    val explicit = videoPhrase.containsMatchIn(body)
    if (!explicit && !(englishVideo.containsMatchIn(body) && englishCall.containsMatchIn(body)) &&
        !("视频" in body && "通话" in body) &&
        !(("視像" in body || "視訊" in body) && "通話" in body)) return null

    val labels = buttons.map { button -> button.labels.map { it.trim().lowercase() } }
    val index = buttons.indices.singleOrNull { i ->
        val button = buttons[i]
        button.visible && button.enabled && button.clickable &&
            labels[i].any { it in videoLabels || (it == "call" && explicit) }
    } ?: return null
    if (buttons.indices.none { i ->
        i != index && buttons[i].visible && labels[i].any { it == "cancel" || it == "取消" }
    }) return null

    if (!matchesRecipient(texts, pending.number) && !namedRecipient(texts, pending.names)) return null
    return index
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

        fun arm(
            target: String?, directVideo: Boolean = false,
            number: String? = null, expectedNames: Set<String> = emptySet()
        ) {
            instance?.cancelPending()
            directVideoLaunch = directVideo
            expiryHandler.removeCallbacks(expire)
            if (target != null) expiryHandler.postDelayed(expire, 60_000)
            client = target
            seenCall = false
            armedAt = SystemClock.elapsedRealtime()
            // Enabling this optional service opts into both confirmation and return.
            val service = instance ?: return
            if (directVideo && target != null && target in clients && !number.isNullOrBlank()) {
                service.pendingConfirm = PendingConfirm(target, number, expectedNames, armedAt + 4500)
                service.handler.postDelayed(service.retry, 120)
            }
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    override fun onServiceConnected() { instance = this }

    private var pendingConfirm: PendingConfirm? = null
    private val retry = object : Runnable {
        override fun run() {
            inspectDialog()
            val pending = pendingConfirm ?: return
            val remaining = pending.deadline - SystemClock.elapsedRealtime()
            if (remaining <= 0) cancelPending() else handler.postDelayed(this, minOf(120L, remaining))
        }
    }

    private fun cancelPending() {
        pendingConfirm = null
        handler.removeCallbacks(retry)
    }

    private fun AccessibilityNodeInfo.labels() =
        listOfNotNull(text?.toString(), contentDescription?.toString()).filter { it.isNotBlank() }

    private fun AccessibilityNodeInfo.button() =
        DialogButton(labels(), isVisibleToUser, isEnabled, isClickable)

    private fun inspectDialog() {
        val pending = pendingConfirm ?: return
        if (SystemClock.elapsedRealtime() >= pending.deadline) return cancelPending()

        // HyperOS can expose the AlertDialog separately from the landing activity.
        val roots = windows.mapNotNull { it.root }.ifEmpty { listOfNotNull(rootInActiveWindow) }
        var candidate: AccessibilityNodeInfo? = null
        for (root in roots) {
            val owner = root.packageName?.toString()
            if (owner != pending.target) continue
            val texts = mutableListOf<String>()
            val buttons = mutableListOf<AccessibilityNodeInfo>()
            val queue = ArrayDeque<AccessibilityNodeInfo>()
            queue.add(root)
            var inspected = 0
            var hasInput = false
            var hasHangup = false
            while (queue.isNotEmpty()) {
                // A truncated window cannot establish uniqueness.
                if (++inspected > 500) return
                val node = queue.removeFirst()
                val id = node.viewIdResourceName?.substringAfterLast('/')
                if (node.isEditable || id == "entry" || id == "conversation_entry") hasInput = true
                if (node.isVisibleToUser && hangup.matches(node)) hasHangup = true
                if (node.packageName?.toString() == owner && node.isVisibleToUser) {
                    if (node.className?.endsWith("Button") == true ||
                        node.viewIdResourceName == "android:id/button1" ||
                        node.viewIdResourceName == "android:id/button2") {
                        buttons.add(node)
                    } else if (!node.isClickable) {
                        texts.addAll(node.labels())
                    }
                }
                for (i in 0 until node.childCount) node.getChild(i)?.let(queue::add)
            }
            if (hasHangup) return cancelPending()
            val index = videoConfirmIndex(pending, owner, texts, buttons.map { it.button() }, hasInput, hasHangup)
                ?: continue
            if (candidate != null) return
            candidate = buttons[index]
        }

        val node = candidate ?: return
        val before = node.button()
        if (!node.refresh() || node.packageName?.toString() != pending.target ||
            !node.isVisibleToUser || !node.isEnabled || !node.isClickable || node.button() != before) return
        if (SystemClock.elapsedRealtime() >= pending.deadline) return cancelPending()
        cancelPending()
        if (node.performAction(AccessibilityNodeInfo.ACTION_CLICK)) {
            Log.d("TapCallCall", "video confirm clicked")
        }
    }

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
        if (pendingConfirm != null && event.eventType == AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) {
            val screen = event.className?.toString().orEmpty()
            val simple = screen.substringAfterLast('.')
            // Cancel if WhatsApp navigated away to an unrelated Activity, but keep armed across AlertDialog / landing activity.
            if (screen.endsWith("Activity") && simple != "CallContactLandingActivity" && simple != "ProfileActivity") {
                cancelPending()
            }
        }
        val root = currentWindow()
        if (root != null && find(root, hangup) != null) {
            cancelPending()
            if (!seenCall) Log.d("TapCallCall", "call screen observed")
            handler.removeCallbacks(confirm)
            confirming = false
            if (!seenCall) {
                expiryHandler.removeCallbacks(expire)
                expiryHandler.postDelayed(expire, 12 * 60 * 60 * 1000L)
            }
            seenCall = true
        } else if (pendingConfirm != null) {
            inspectDialog()
        } else if (root != null && seenCall && !confirming && find(root, postCall) != null) {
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
        instance = null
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
