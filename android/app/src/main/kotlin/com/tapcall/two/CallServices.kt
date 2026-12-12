package com.tapcall.two

import android.accessibilityservice.AccessibilityService
import android.app.ActivityOptions
import android.app.Notification
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Rect
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.util.Log
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityWindowInfo
import java.io.FileDescriptor
import java.io.PrintWriter
import java.util.ArrayDeque
import java.util.concurrent.atomic.AtomicReference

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

private fun phoneNumbers(values: List<String>) = values.flatMap { text ->
    embeddedNumber.findAll(text).mapNotNull { internationalDigits(it.value) }
}

internal fun matchesRecipient(values: List<String>, number: String): Boolean {
    val numbers = phoneNumbers(values)
    return numbers.isNotEmpty() && numbers.all { it == number }
}

internal data class PendingConfirm(
    val target: String, val number: String, val names: Set<String>, val deadline: Long,
    val fromChatFallback: Boolean = false
)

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
private val chatConfirmLabels = setOf(
    "通话", "视频通话", "发起视频通话", "开始视频通话",
    "通話", "視像通話", "視訊通話", "開始視像通話", "開始視訊通話",
    "call", "video call", "start video call"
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
    if (pending.fromChatFallback) {
        // The chat header already established identity. A conflicting number still vetoes the tap.
        if (!explicit || audioLabel.containsMatchIn(body)) return null
        if (phoneNumbers(texts + buttons.flatMap { it.labels }).any { it != pending.number }) return null
    } else if (!explicit && !(englishVideo.containsMatchIn(body) && englishCall.containsMatchIn(body)) &&
        !("视频" in body && "通话" in body) &&
        !(("視像" in body || "視訊" in body) && "通話" in body)) return null

    val labels = buttons.map { button -> button.labels.map { it.trim().lowercase() } }
    val index = buttons.indices.singleOrNull { i ->
        val button = buttons[i]
        if (!button.visible || !button.enabled || !button.clickable) return@singleOrNull false
        if (pending.fromChatFallback) labels[i].any { it in chatConfirmLabels }
        else labels[i].any { it in videoLabels || (it == "call" && explicit) }
    } ?: return null
    if (buttons.indices.none { i ->
        i != index && buttons[i].visible && labels[i].any { it == "cancel" || it == "取消" }
    }) return null

    if (!pending.fromChatFallback && !matchesRecipient(texts, pending.number) &&
        !namedRecipient(texts, pending.names)) return null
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

internal fun chatRecipient(header: List<String>, number: String, names: Set<String>): Boolean {
    val labels = header.map { it.normalized() }
    val phones = phoneNumbers(labels)
    if (phones.isNotEmpty()) return phones.all { it == number }
    // Require the full title, including for short names and unsegmented Chinese text.
    return names.any { it.isNotBlank() && it.normalized() in labels }
}

private val cancelLabels = setOf("cancel", "取消")
private val audioLabel = Regex("""语音|語音|\b(?:voice|audio)\b""")

internal fun chatVideoIndex(controls: List<List<String>>): Int? =
    controls.indices.singleOrNull { index ->
        val labels = controls[index].map { it.normalized() }
        labels.any { it in videoLabels } && labels.none { audioLabel.containsMatchIn(it) }
    }

private fun AccessibilityNodeInfo.bounds() = Rect().also { getBoundsInScreen(it) }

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

        private var launch: CallLaunchSession? = null

        internal fun armVideo(session: CallLaunchSession, fromChatFallback: Boolean = false) {
            arm(session.targetPackage, true, session.expectedNumber, session.expectedNames, fromChatFallback)
            launch = session
            instance?.trace("video armed id=${session.sessionId}")
        }

        internal fun armChatVideoFallback(session: CallLaunchSession) {
            val service = instance ?: return
            if (session.phase != LaunchPhase.CHAT_DISPATCHED || session.targetPackage !in clients) return
            arm(session.targetPackage)
            launch = session
            service.pendingChat = PendingConfirm(session.targetPackage, session.expectedNumber,
                session.expectedNames, armedAt + 6500)
            service.trace("chat armed id=${session.sessionId}")
            service.handler.postDelayed(service.retry, 120)
        }

        internal fun cancelLaunch(session: CallLaunchSession) {
            if (launch === session && !seenCall) arm(null)
        }

        // The shortcut trampoline can briefly reveal TapCall before the call UI exists.
        fun awaitingCallScreen() = client != null && !seenCall &&
            ((directVideoLaunch && SystemClock.elapsedRealtime() - armedAt < 2500) ||
                (instance?.pendingChat?.deadline ?: 0L) > SystemClock.elapsedRealtime())

        fun arm(
            target: String?, directVideo: Boolean = false,
            number: String? = null, expectedNames: Set<String> = emptySet(),
            fromChatFallback: Boolean = false
        ) {
            if (target == null) {
                launch?.cancel()
                instance?.stopAudioWatch()
            }
            launch = null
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
                service.pendingConfirm.set(PendingConfirm(target, number, expectedNames, armedAt + 4500, fromChatFallback))
                service.handler.postDelayed(service.retry, 120)
            }
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    override fun onServiceConnected() { instance = this }

    private val diagnostics = CallDiagnostics(15)
    internal fun trace(message: String) = diagnostics.trace(message)

    override fun dump(fd: FileDescriptor, writer: PrintWriter, args: Array<out String>) =
        diagnostics.dump(writer)

    private var pendingChat: PendingConfirm? = null
    private val pendingConfirm = AtomicReference<PendingConfirm?>()
    private val retry = object : Runnable {
        override fun run() {
            val chat = pendingChat
            if (chat != null) {
                inspectChat(chat)
                if (pendingChat !== chat) return
            } else inspectDialog()
            val pending = pendingChat ?: pendingConfirm.get() ?: return
            val remaining = pending.deadline - SystemClock.elapsedRealtime()
            if (remaining <= 0) expirePending() else handler.postDelayed(this, minOf(120L, remaining))
        }
    }

    private fun expirePending() {
        if (pendingChat != null) {
            trace("chat expired")
            launch?.cancel()
        }
        cancelPending()
    }

    private fun cancelPending() {
        pendingChat = null
        pendingConfirm.set(null)
        handler.removeCallbacks(retry)
    }

    private fun AccessibilityNodeInfo.labels() =
        listOfNotNull(text?.toString(), contentDescription?.toString()).filter { it.isNotBlank() }

    private fun AccessibilityNodeInfo.button() =
        DialogButton(labels(), isVisibleToUser, isEnabled, isClickable)

    private fun inspectChat(token: PendingConfirm) {
        val session = launch ?: return
        if (SystemClock.elapsedRealtime() >= token.deadline) return expirePending()
        val root = currentWindow() ?: return
        val window = root.bounds()
        if (window.isEmpty || root.packageName?.toString() != token.target) return
        fun inTop(rect: Rect, percent: Int) = !rect.isEmpty && window.contains(rect) &&
            rect.bottom <= window.top + window.height() * percent / 100

        val nodes = root.boardNodes(501).toList()
        if (nodes.size > 500) return
        val header = mutableListOf<AccessibilityNodeInfo>()
        val headerNumbers = mutableListOf<String>()
        val controls = linkedMapOf<AccessibilityNodeInfo, MutableSet<AccessibilityNodeInfo>>()
        var composer = false
        for (node in nodes) {
            if (!node.isVisibleToUser || node.packageName?.toString() != token.target) continue
            if (hangup.matches(node)) return observeCall()
            val id = node.viewIdResourceName?.substringAfterLast('/')
            if (node.viewIdResourceName == "android:id/button2" ||
                (node.isClickable && node.labels().any { it.normalized() in cancelLabels })) return
            val rect = node.bounds()
            if (node.isEditable || node.className?.endsWith("EditText") == true) {
                if (node.isEnabled && rect.centerY() > window.centerY() &&
                    (id == "entry" || id == "conversation_entry" || node.isEditable)) composer = true
                continue
            }
            if (!inTop(rect, 25)) continue
            val labels = node.labels()
            headerNumbers.addAll(labels.filter { embeddedNumber.containsMatchIn(it) })
            val title = id == "conversation_contact_name" || id == "conversation_contact_name_text"
            if (title || node.className?.endsWith("TextView") == true ||
                (!node.isClickable && node.text != null)) header.add(node)
            if (title || !node.isEnabled || !inTop(rect, 22)) continue
            val target = if (node.isClickable) node else node.parent ?: continue
            if (!target.isClickable || !target.isEnabled || !target.isVisibleToUser ||
                target.packageName?.toString() != token.target || !inTop(target.bounds(), 22)) continue
            controls.getOrPut(target) { mutableSetOf(target) }.add(node)
        }
        if (!composer) return
        val controlLabels = controls.values.map { group -> group.flatMap { it.labels() } }
        val index = chatVideoIndex(controlLabels) ?: return
        val button = controls.keys.elementAt(index)
        val toolbar = button.bounds()
        // Restrict evidence to the title row, never a message below the toolbar.
        val titles = header.filter { node ->
            node.bounds().centerY() in toolbar.top..toolbar.bottom &&
                node != button && node.parent != button
        }
        if (headerNumbers.isNotEmpty() && !matchesRecipient(headerNumbers, token.number)) return
        if (!chatRecipient(titles.flatMap { it.labels() }, token.number, token.names)) return
        // A chat switch can reuse the toolbar, including its clickable parent.
        fun unchanged(node: AccessibilityNodeInfo): Boolean {
            val before = node.labels()
            val bounds = node.bounds()
            return node.refresh() && node.packageName?.toString() == token.target &&
                node.isVisibleToUser && node.labels() == before && node.bounds() == bounds
        }
        if (!titles.all(::unchanged) || !controls.getValue(button).all { unchanged(it) && it.isEnabled } ||
            !button.isClickable || pendingChat !== token || SystemClock.elapsedRealtime() >= token.deadline) return

        cancelPending()
        val clicked = button.performAction(AccessibilityNodeInfo.ACTION_CLICK)
        trace("chat video clicked=$clicked")
        if (clicked) {
            armVideo(session, fromChatFallback = true)
            session.complete()
        } else {
            session.cancel()
            cancelPending()
        }
    }

    private fun inspectDialog() {
        val pending = pendingConfirm.get() ?: return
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
            var conflictingLink = false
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
                    } else if (pending.fromChatFallback) {
                        // A linked number can veto confirmation but cannot supply the video prompt.
                        if (phoneNumbers(node.labels()).any { it != pending.number }) conflictingLink = true
                    }
                }
                for (i in 0 until node.childCount) node.getChild(i)?.let(queue::add)
            }
            if (hasHangup) return observeCall()
            if (conflictingLink) continue
            val actions = buttons.map { it.button() }
            val labels = actions.flatMap { it.labels }.map { it.normalized() }
            if (!hasInput && labels.any { it in cancelLabels } &&
                (labels.any { it in videoLabels } || texts.any { videoPhrase.containsMatchIn(it.normalized()) })) {
                observeDialog()
            }
            val index = videoConfirmIndex(pending, owner, texts, actions, hasInput, hasHangup)
                ?: continue
            observeDialog()
            if (candidate != null) return
            candidate = buttons[index]
        }

        val node = candidate ?: return
        val before = node.button()
        if (!node.refresh() || node.packageName?.toString() != pending.target ||
            !node.isVisibleToUser || !node.isEnabled || !node.isClickable || node.button() != before) return
        if (SystemClock.elapsedRealtime() >= pending.deadline) return cancelPending()
        if (!pendingConfirm.compareAndSet(pending, null)) return
        handler.removeCallbacks(retry)
        if (node.performAction(AccessibilityNodeInfo.ACTION_CLICK)) {
            trace("video confirm clicked")
        }
    }

    private var confirming = false
    private var checksLeft = 0
    private var audioModeListener: Any? = null

    private fun startAudioWatch() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || audioModeListener != null) return
        val audio = getSystemService(AUDIO_SERVICE) as AudioManager
        val listener = AudioManager.OnModeChangedListener { mode ->
            if (mode == AudioManager.MODE_NORMAL && confirming) {
                handler.removeCallbacks(confirm)
                confirm.run()
            }
        }
        audioModeListener = listener
        audio.addOnModeChangedListener(mainExecutor, listener)
    }

    private fun stopAudioWatch() {
        val listener = audioModeListener ?: return
        audioModeListener = null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && listener is AudioManager.OnModeChangedListener) {
            (getSystemService(AUDIO_SERVICE) as AudioManager).removeOnModeChangedListener(listener)
        }
    }

    private val confirm: Runnable = object : Runnable {
        override fun run() {
            confirming = false
            val root = currentWindow()
            if (seenCall && root != null && find(root, hangup) == null && find(root, postCall) != null) {
                val audio = getSystemService(AUDIO_SERVICE) as AudioManager
                if (audio.mode == AudioManager.MODE_NORMAL) {
                    stopAudioWatch()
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
                    handler.postDelayed(this, 100)
                } else {
                    stopAudioWatch()
                }
            } else {
                stopAudioWatch()
            }
        }
    }

    private fun currentWindow(): AccessibilityNodeInfo? {
        val target = client ?: return null
        return rootInActiveWindow?.takeIf { it.packageName?.toString() == target }
    }

    private fun observeDialog() {
        if (launch?.sawDialog == false) trace("video dialog observed")
        launch?.onDialogSeen()
    }

    private fun observeCall() {
        launch?.onCallSeen()
        cancelPending()
        if (!seenCall) trace("call screen observed")
        handler.removeCallbacks(confirm)
        stopAudioWatch()
        confirming = false
        if (!seenCall) {
            expiryHandler.removeCallbacks(expire)
            expiryHandler.postDelayed(expire, 12 * 60 * 60 * 1000L)
        }
        seenCall = true
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent) {
        if (client == null || event.packageName?.toString() != client) return
        if (!seenCall && SystemClock.elapsedRealtime() - armedAt > 60000) {
            arm(null)
            return
        }
        if (pendingConfirm.get() != null && event.eventType == AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) {
            val screen = event.className?.toString().orEmpty()
            val simple = screen.substringAfterLast('.')
            // Cancel if WhatsApp navigated away to an unrelated Activity, but keep armed across AlertDialog / landing activity.
            if (screen.endsWith("Activity") && simple != "CallContactLandingActivity" && simple != "ProfileActivity") {
                cancelPending()
            }
        }
        val root = currentWindow()
        if (root != null && find(root, hangup) != null) {
            observeCall()
        } else if (pendingChat != null) {
            pendingChat?.let(::inspectChat)
        } else if (pendingConfirm.get() != null) {
            inspectDialog()
        } else if (root != null && seenCall && !confirming && find(root, postCall) != null) {
            // Android may release call audio after the last WhatsApp window event.
            // Check immediately, listen for instant mode change (API 31+), and fall back to 100 ms polling.
            confirming = true
            checksLeft = 50
            startAudioWatch()
            confirm.run()
        }
    }

    override fun onInterrupt() {
        confirming = false
        handler.removeCallbacks(confirm)
        stopAudioWatch()
        arm(null)
    }

    override fun onDestroy() {
        onInterrupt()
        instance = null
        super.onDestroy()
    }
}

private val spacing = Regex("""\s+""")
private val bidiMarks = Regex("[\u200e\u200f\u2066-\u2069]")
private fun String.normalized() = replace(bidiMarks, "")
    .trim().lowercase().replace(spacing, " ")

internal data class BoardNode(
    val kind: String, val text: String = "", val description: String = "",
    val id: String = "", val visible: Boolean = true, val clickable: Boolean = false,
    val editable: Boolean = false
)

internal data class BoardControl(val ids: Set<String>, val labels: Set<String>) {
    fun matches(node: BoardNode, banner: Boolean = false): Boolean {
        if (!node.visible) return false
        if (!banner && node.id in ids) return true
        val button = node.kind.endsWith("Button")
        val image = node.kind == "ImageView"
        val text = node.kind == "TextView"
        if (banner && !button && !image && !text) return false
        return ((button || image || node.clickable || banner) && node.description.normalized() in labels) ||
            ((button || (text && node.clickable) || banner) && node.text.normalized() in labels)
    }
}

internal val boardAnswer = BoardControl(
    setOf("accept_call", "accept_call_button", "accept_call_btn", "answer_call_btn", "voip_call_answer_btn", "answer_btn"),
    setOf("answer call", "accept call", "answer", "accept", "video", "video call", "voice call",
        "answer video call", "answer voice call",
        "接聽", "接听", "接听视频通话", "接听语音通话", "接聽視像通話", "接聽視訊通話", "接聽語音通話",
        "视频", "視像", "視訊", "视频通话", "语音通话", "視像通話", "視訊通話", "語音通話", "接听通话", "接聽通話"))
internal val boardDecline = BoardControl(
    setOf("reject_call", "decline_call_button", "reject_call_btn", "decline_call_btn"),
    setOf("decline call", "reject call", "decline", "reject", "ignore", "拒接", "拒絕來電", "拒绝来电",
        "拒绝", "拒絕", "挂断", "掛斷", "拒绝接听", "拒絕接聽", "忽略"))
internal val boardHangup = BoardControl(
    hangup.ids + setOf("voip_call_end_btn", "call_end_btn", "decline_call_btn"),
    hangup.labels + setOf("hangup", "end video call", "end voice call", "结束视频通话", "結束視像通話",
        "結束視訊通話", "挂断通话", "掛斷通話", "结束", "結束"))

private val callControls = listOf(boardAnswer, boardDecline, boardHangup)
private val videoOnly = setOf("video", "video call", "voice call", "视频", "視像", "視訊",
    "视频通话", "语音通话", "視像通話", "視訊通話", "語音通話")
private val genericActions = videoOnly + setOf("accept", "ignore", "忽略")
private val shortEnd = setOf("结束", "結束")
private val actionWords = callControls.flatMap { it.labels }.distinct()
    .filterNot { it in videoOnly || it in shortEnd }
    .sortedByDescending { it.length }
    .joinToString("|") { if (it.first() in 'a'..'z') """\b$it\b""" else it }
    .toRegex()

// Match longer phrases first (拒绝接听 contains 接听). Bare Video and End require exact titles.
internal fun notificationControl(title: String): BoardControl? {
    val value = title.normalized()
    // 挂断 is a decline in a ringing pair and a hang-up in an ongoing notification.
    callControls.firstOrNull { value in it.labels }?.let { return it }
    return actionWords.findAll(value).map { match ->
        callControls.first { match.value in it.labels }
    }.distinct().singleOrNull()
}

internal fun ongoingActionIndex(owner: String, titles: List<String>, creators: List<String?>): Int? {
    if (owner !in clients || titles.size != creators.size) return null
    if (titles.any { notificationControl(it) == boardAnswer }) return null
    return titles.indices.singleOrNull { titles[it].normalized() in boardHangup.labels }
        ?.takeIf { creators[it] == owner }
}

private val notificationHosts = setOf("com.android.systemui", "com.miui.notification", "com.miui.systemui")

internal fun notificationHost(owner: String?, systemWindow: Boolean) =
    owner in notificationHosts || (owner == null && systemWindow)

internal fun incomingBanner(
    owner: String?, nodes: List<BoardNode>, accept: BoardControl = boardAnswer,
    reject: BoardControl = boardDecline, systemWindow: Boolean = false
): Boolean {
    return bannerSearch(owner, systemWindow, accept, reject, nodes.indices.asSequence(),
        emptySequence()) { nodes[it] }.found
}

internal data class ActionToken<T>(val intent: T, val creator: String?)
internal data class NamedAction<T>(val title: String, val token: ActionToken<T>?)

internal class CallSnapshot<T>(
    val owner: String, val actions: List<NamedAction<T>>,
    val answer: ActionToken<T>? = null, val decline: ActionToken<T>? = null,
    val hang: ActionToken<T>? = null, val type: Int? = null
) {
    private fun incomingAction(extra: ActionToken<T>?, control: BoardControl): ActionToken<T>? {
        if (owner !in clients) return null
        if (extra?.creator == owner) return extra
        // CallStyle can repeat a standard action. Distinct owned intents remain ambiguous.
        return actions.filter { it.token?.creator == owner && notificationControl(it.title) == control }
            .mapNotNull { it.token }.distinct().singleOrNull()
    }

    private val pickUp = incomingAction(answer, boardAnswer)
    private val reject = incomingAction(decline, boardDecline)
    val creatorMatch = ownedIncomingActions(owner, pickUp?.creator, reject?.creator)
    val pair = if (type != Notification.CallStyle.CALL_TYPE_ONGOING && creatorMatch &&
        pickUp != null && reject != null && pickUp.intent != reject.intent)
        pickUp.intent to reject.intent else null

    fun ongoing(ringing: Boolean): ActionToken<T>? {
        if (owner !in clients || type == Notification.CallStyle.CALL_TYPE_INCOMING || answer != null ||
            decline != null || actions.any { notificationControl(it.title) == boardAnswer }) return null
        if (hang != null) return hang.takeIf { it.creator == owner }
        // A partial ringing update with just 挂断 must not replace a verified pair.
        if (ringing && type != Notification.CallStyle.CALL_TYPE_ONGOING &&
            actions.any { notificationControl(it.title) == boardDecline }) return null
        return ongoingActionIndex(owner, actions.map { it.title },
            actions.map { it.token?.creator })?.let { actions[it].token }
    }
}

@Suppress("DEPRECATION")
internal fun answerLaunchMode(sdk: Int, answer: Boolean): Int? = when {
    !answer || sdk < 34 -> null
    sdk >= 36 -> ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOW_IF_VISIBLE
    else -> ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED
}

internal fun clientActionIndex(
    nodes: List<BoardNode>, accept: Boolean, active: Boolean, ringing: Boolean, inCall: Boolean
): Int? {
    if (nodes.any { it.editable || it.id == "entry" || it.id == "conversation_entry" }) return null
    val control = if (accept) boardAnswer else boardDecline
    // Prefer an explicit call ID over a generic label such as an in-call Video toggle.
    val byId = nodes.indexOfFirst { it.visible && it.id in control.ids }
    if (byId >= 0) return byId
    val specific = nodes.indexOfFirst { node ->
        control.matches(node) && listOf(node.text, node.description).any {
            val label = it.normalized()
            label in control.labels && label !in genericActions
        }
    }
    if (specific >= 0) return specific
    if (!inCall) {
        val index = nodes.indexOfFirst { control.matches(it) }
        val other = if (accept) boardDecline else boardAnswer
        if (index >= 0 && (ringing || nodes.indices.any { it != index && other.matches(nodes[it]) })) return index
    }
    if (accept || !active) return null
    return nodes.indexOfFirst { node ->
        boardHangup.matches(node) && (inCall || node.id in boardHangup.ids ||
            (node.text.normalized() !in shortEnd && node.description.normalized() !in shortEnd))
    }.takeIf { it >= 0 }
}

// Visibility belongs to each control. An invisible shade wrapper can have visible children.
internal fun <T> breadthFirst(root: T, limit: Int, children: (T) -> Sequence<T>): Sequence<T> = sequence {
    val queue = ArrayDeque<T>()
    queue.add(root)
    var remaining = limit - 1
    while (queue.isNotEmpty()) {
        val node = queue.removeFirst()
        yield(node)
        if (remaining > 0) {
            for (child in children(node)) {
                queue.add(child)
                if (--remaining == 0) break
            }
        }
    }
}

private fun AccessibilityNodeInfo.boardNodes(limit: Int) = breadthFirst(this, limit) { node ->
    (0 until node.childCount).asSequence().mapNotNull { node.getChild(it) }
}

internal enum class BannerMatch(val found: Boolean = false) {
    SKIP, NONE, ANSWER_ONLY, DECLINE_ONLY, INDEXED(true), WALK(true)
}

internal fun <T : Any> bannerSearch(
    owner: String?, systemWindow: Boolean, accept: BoardControl, reject: BoardControl,
    indexed: Sequence<T>, fallback: Sequence<T>, describe: (T) -> BoardNode
): BannerMatch {
    if (!notificationHost(owner, systemWindow)) return BannerMatch.SKIP
    var answer: T? = null
    var decline: T? = null
    fun scan(nodes: Sequence<T>): Boolean {
        for (node in nodes) {
            val info = describe(node)
            val yes = accept.matches(info, true)
            val no = reject.matches(info, true)
            // Several framework queries can return the very same node.
            if (yes && decline != null && decline != node) return true
            if (no && answer != null && answer != node) return true
            if (yes) answer = node
            if (no) decline = node
        }
        return false
    }
    // Framework searches are not subject to the local traversal budget.
    return when {
        scan(indexed) -> BannerMatch.INDEXED
        scan(fallback) -> BannerMatch.WALK
        answer != null -> BannerMatch.ANSWER_ONLY
        decline != null -> BannerMatch.DECLINE_ONLY
        else -> BannerMatch.NONE
    }
}

private fun AccessibilityNodeInfo.boardNode() = BoardNode(
    className.toString().substringAfterLast('.'), text?.toString().orEmpty(),
    contentDescription?.toString().orEmpty(), viewIdResourceName?.substringAfterLast('/').orEmpty(),
    isVisibleToUser, isClickable, isEditable
)

// Accessibility events have no removal callback. Keep one expiring, single-use action set.
internal class BoardCalls<R, H> {
    private var expires = 0L
    private var ringingOwner: String? = null
    var incoming: R? = null
        private set
    var ongoingHangup: H? = null
        private set

    fun ring(owner: String, call: R, now: Long) {
        ringingOwner = owner
        incoming = call
        ongoingHangup = null
        expires = now + 60_000
    }

    fun ongoing(owner: String, creator: String?, end: H?, now: Long): Boolean {
        expire(now)
        if (end == null || owner !in clients || creator != owner ||
            (ringingOwner != null && ringingOwner != owner)) return false
        clear()
        ongoingHangup = end
        expires = now + 12 * 60 * 60 * 1000L
        return true
    }

    fun expire(now: Long) {
        if (now >= expires) clear()
    }

    fun clear() {
        ringingOwner = null
        incoming = null
        ongoingHangup = null
    }
}

private fun PendingIntent.token() = ActionToken(this, creatorPackage)

@Suppress("DEPRECATION")
private fun Notification.extraToken(key: String) =
    (extras?.getParcelable<android.os.Parcelable>(key) as? PendingIntent)?.token()

private fun Notification.snapshot(owner: String): CallSnapshot<PendingIntent> {
    val actions = this.actions.orEmpty().map {
        NamedAction(it.title?.toString().orEmpty(), it.actionIntent?.token())
    }
    val answer = this.extraToken(Notification.EXTRA_ANSWER_INTENT)
    val decline = this.extraToken(Notification.EXTRA_DECLINE_INTENT)
    val hang = this.extraToken(Notification.EXTRA_HANG_UP_INTENT)
    val type = this.extras?.getInt(Notification.EXTRA_CALL_TYPE)
    return CallSnapshot(owner, actions, answer, decline, hang, type)
}

private fun PendingIntent.sendCallAction(context: Context, mode: Int?) {
    if (Build.VERSION.SDK_INT >= 34 && mode != null) {
        val options = ActivityOptions.makeBasic().setPendingIntentBackgroundActivityStartMode(mode)
        send(context, 0, null, null, null, null, options.toBundle())
    } else {
        send()
    }
}

private class CallDiagnostics(private val capacity: Int = 10) {
    private val history = ArrayDeque<String>()

    fun trace(message: String) {
        val line = "t=${SystemClock.elapsedRealtime()} $message"
        synchronized(history) {
            if (history.size == capacity) history.removeFirst()
            history.addLast(line)
        }
        Log.i("TapCallCall", line)
    }

    fun dump(writer: PrintWriter) {
        synchronized(history) { history.forEach { writer.println(it) } }
    }
}

internal fun enabledListenerEntry(setting: String?, full: String, short: String): String? =
    setting?.splitToSequence(':')?.firstOrNull { it == full || it == short }

internal fun <T> List<CallSnapshot<T>>.incomingCall() = firstOrNull { it.pair != null }

internal fun <T> List<CallSnapshot<T>>.ongoingHangup(): T? {
    if (incomingCall() != null) return null
    return firstNotNullOfOrNull { it.ongoing(ringing = false)?.intent }
}

class CallNotificationService : NotificationListenerService() {
    companion object {
        var instance: CallNotificationService? = null
            private set

        fun isEnabled(context: Context): Boolean {
            val component = ComponentName(context, CallNotificationService::class.java)
            val setting = Settings.Secure.getString(context.contentResolver, "enabled_notification_listeners")
            val entry = enabledListenerEntry(setting, component.flattenToString(), component.flattenToShortString())
                ?: return false
            return ComponentName.unflattenFromString(entry) == component
        }
    }

    private val diagnostics = CallDiagnostics()
    private fun trace(message: String) = diagnostics.trace(message)

    override fun dump(fd: FileDescriptor, writer: PrintWriter, args: Array<out String>) =
        diagnostics.dump(writer)

    override fun onListenerConnected() {
        instance = this
        trace("nls connected")
    }

    override fun onListenerDisconnected() {
        if (instance === this) instance = null
        trace("nls disconnected")
    }

    override fun onDestroy() {
        if (instance === this) instance = null
        super.onDestroy()
    }

    private data class LiveCalls(val count: Int, val snapshots: List<CallSnapshot<PendingIntent>>)

    private fun liveCalls(): LiveCalls {
        val active = try {
            activeNotifications.orEmpty()
        } catch (_: RuntimeException) {
            // Includes SecurityException if access was revoked during the press.
            trace("nls query failed")
            return LiveCalls(0, emptyList())
        }
        val records = active.filter {
            it.packageName in clients && it.notification.category == Notification.CATEGORY_CALL
        }
        val snapshots = records.flatMap { record ->
            val main = record.notification
            // Keep each version and each group member independent.
            listOfNotNull(main, main.publicVersion?.takeIf { it.category == Notification.CATEGORY_CALL })
                .map { it.snapshot(record.packageName) }
        }
        return LiveCalls(records.size, snapshots)
    }

    private fun dispatch(intent: PendingIntent?, mode: Int? = null): Boolean {
        if (intent == null) return false
        return try {
            intent.sendCallAction(this, mode)
            true
        } catch (_: PendingIntent.CanceledException) {
            false
        } catch (_: SecurityException) {
            false
        }
    }

    fun pressIncoming(accept: Boolean): Boolean {
        val (count, calls) = liveCalls()
        val selected = calls.incomingCall()
        val pair = selected?.pair
        val mode = answerLaunchMode(Build.VERSION.SDK_INT, accept && pair != null)
        val success = dispatch(if (accept) pair?.first else pair?.second, mode)
        val info = selected ?: calls.maxByOrNull { it.actions.size }
        trace("nls pressIncoming accept=$accept activeCalls=$count actions=${info?.actions?.size ?: 0} " +
            "hasExtraAnswer=${info?.answer != null} hasExtraDecline=${info?.decline != null} " +
            "creatorMatch=${info?.creatorMatch == true} bal=${mode ?: "default"} success=$success")
        return success
    }

    fun pressOngoingHangup(): Boolean {
        val (count, calls) = liveCalls()
        val success = dispatch(calls.ongoingHangup())
        trace("nls pressOngoingHangup activeCalls=$count success=$success")
        return success
    }
}

class BoardCallService : AccessibilityService() {
    companion object {
        var instance: BoardCallService? = null
            private set
    }

    private data class CallAction(val intent: PendingIntent, val control: BoardControl)
    private data class Incoming(val owner: String, val accept: CallAction, val reject: CallAction)
    private val calls = BoardCalls<Incoming, PendingIntent>()

    private val diagnostics = CallDiagnostics()
    private fun trace(message: String) = diagnostics.trace(message)

    override fun dump(fd: FileDescriptor, writer: PrintWriter, args: Array<out String>) =
        diagnostics.dump(writer)

    override fun onServiceConnected() {
        instance = this
        trace("connected")
    }

    override fun onDestroy() {
        onInterrupt()
        if (instance === this) instance = null
        super.onDestroy()
    }

    override fun onInterrupt() {
        calls.clear()
        trace("interrupt cleared")
    }

    @Suppress("DEPRECATION")
    override fun onAccessibilityEvent(event: AccessibilityEvent) {
        if (event.eventType != AccessibilityEvent.TYPE_NOTIFICATION_STATE_CHANGED) return
        val owner = event.packageName?.toString() ?: return
        if (owner !in clients) return
        val notification = event.parcelableData as? Notification
            ?: return trace("event pkg=$owner noNotification")
        if (notification.category != Notification.CATEGORY_CALL) {
            return trace("event pkg=$owner category=other actions=${notification.actions?.size ?: 0}")
        }
        // Summary and child are independent snapshots. Never splice two sets of actions.
        if (!capture(owner, notification, "main")) {
            notification.publicVersion?.takeIf { it.category == Notification.CATEGORY_CALL }
                ?.let { capture(owner, it, "public") }
        }
    }

    private fun capture(owner: String, notification: Notification, source: String): Boolean {
        val snapshot = notification.snapshot(owner)
        val actions = snapshot.actions
        val summary = notification.flags and Notification.FLAG_GROUP_SUMMARY != 0
        val controls = actions.take(6).joinToString(",") {
            val name = when (notificationControl(it.title)) {
                boardAnswer -> "answer"
                boardDecline -> "decline"
                boardHangup -> "hangup"
                else -> "other"
            }
            "$name:${it.token?.creator == owner}"
        }
        val info = "event pkg=$owner category=call source=$source summary=$summary actions=${actions.size} " +
            "hasExtraAnswer=${snapshot.answer != null} hasExtraDecline=${snapshot.decline != null} " +
            "controls=[$controls] creatorMatch=${snapshot.creatorMatch}"
        val now = SystemClock.elapsedRealtime()
        calls.expire(now)
        fun action(intent: PendingIntent, control: BoardControl): CallAction {
            val titles = actions.filter { it.token?.intent == intent }
                .map { it.title.normalized() }.filter { it.isNotEmpty() }
            return CallAction(intent, control.copy(labels = control.labels + titles))
        }
        snapshot.pair?.let { (pickUp, reject) ->
            calls.ring(owner, Incoming(owner, action(pickUp, boardAnswer), action(reject, boardDecline)), now)
            trace("$info state=ringing")
            return true
        }
        val end = snapshot.ongoing(calls.incoming != null)
        if (calls.ongoing(owner, end?.creator, end?.intent, now)) {
            trace("$info state=ongoing")
            return true
        }
        trace("$info ignored ringing=${calls.incoming != null}")
        return false
    }

    private fun pressInClient(root: AccessibilityNodeInfo, accept: Boolean, active: Boolean): Boolean {
        val owner = root.packageName?.toString() ?: return false
        if (owner !in clients) return false
        val nodes = root.boardNodes(501).toList()
        if (nodes.size > 500) return false
        val inCall = calls.ongoingHangup?.creatorPackage == owner ||
            (getSystemService(AUDIO_SERVICE) as AudioManager).mode == AudioManager.MODE_IN_COMMUNICATION
        val index = clientActionIndex(nodes.map { it.boardNode() }, accept, active, calls.incoming?.owner == owner, inCall)
            ?: return false
        var node: AccessibilityNodeInfo? = nodes[index]
        while (node != null && node.packageName?.toString() == owner) {
            if (node.isClickable && node.isEnabled && node.isVisibleToUser)
                return node.performAction(AccessibilityNodeInfo.ACTION_CLICK)
            node = node.parent
        }
        return false
    }

    private fun banner(root: AccessibilityNodeInfo, system: Boolean, call: Incoming?): BannerMatch {
        val indexed = sequence {
            yieldAll(root.findAccessibilityNodeInfosByViewId("android:id/action0"))
            // Query short stable fragments, then require exact normalized control labels.
            for (word in listOf("拒接", "视频通话", "接听", "拒绝", "接聽", "拒絕", "視像", "視訊",
                "decline", "answer", "video call", "reject", "accept")) {
                yieldAll(root.findAccessibilityNodeInfosByText(word))
            }
        }
        // With no verified intent, collect only cheap diagnostic evidence.
        val walk = if (call == null) emptySequence() else root.boardNodes(2000)
        return bannerSearch(root.packageName?.toString(), system, call?.accept?.control ?: boardAnswer,
            call?.reject?.control ?: boardDecline, indexed, walk) { it.boardNode() }
    }

    fun press(accept: Boolean): Boolean {
        calls.expire(SystemClock.elapsedRealtime())
        val call = calls.incoming
        val active = rootInActiveWindow
        val seen = mutableListOf<String>()
        fun result(path: String, success: Boolean): Boolean {
            trace("press accept=$accept incoming=${call != null} path=$path success=$success windows=$seen")
            return success
        }
        fun send(path: String, intent: PendingIntent, answer: Boolean = false): Boolean {
            calls.clear()
            val mode = answerLaunchMode(Build.VERSION.SDK_INT, answer)
            val dispatch = "$path bal=${mode ?: "default"}"
            return try {
                intent.sendCallAction(this, mode)
                result(dispatch, true)
            } catch (_: PendingIntent.CanceledException) {
                result("$dispatch canceled", false)
            } catch (_: SecurityException) {
                result("$dispatch denied", false)
            }
        }

        seen.add("active=${active?.packageName}")
        if (active != null && pressInClient(active, accept, true)) {
            calls.clear()
            return result("activeClient", true)
        }
        val roots = windows.mapNotNull { window ->
            val root = window.root
            seen.add("${window.type}=${if (root == null) "noRoot" else root.packageName}")
            root?.let { it to window.type }
        }
        if (roots.any { (root, _) -> root != active && pressInClient(root, accept, false) }) {
            calls.clear()
            return result("windowClient", true)
        }
        // SystemUI supplies visibility evidence only. Never click a generic notification.
        if (!accept) calls.ongoingHangup?.let { return send("ongoingHangup", it) }
        val candidates = roots.toMutableList()
        if (active != null && roots.none { it.first == active }) candidates.add(active to 0)
        for ((root, type) in candidates) {
            val match = banner(root, type == AccessibilityWindowInfo.TYPE_SYSTEM, call)
            if (match == BannerMatch.SKIP) continue
            seen.add("${root.packageName}:$match")
            if (call != null && match.found) {
                val action = if (accept) call.accept else call.reject
                return send("incomingNotification", action.intent, accept)
            }
        }
        return result("none", false)
    }
}
