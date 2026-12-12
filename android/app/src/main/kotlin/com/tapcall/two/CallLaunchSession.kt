package com.tapcall.two

internal enum class LaunchPhase {
    DIRECT_DISPATCHED, BOUNCE_CANDIDATE, CHAT_DISPATCHED, COMPLETED, CANCELLED
}

// Activity lifecycle and accessibility callbacks share the main looper.
internal class CallLaunchSession(
    val sessionId: Long,
    val targetPackage: String,
    val expectedNumber: String,
    val expectedNames: Set<String>,
    val startedAt: Long,
    adaptive: Boolean = false
) {
    var phase = if (adaptive) LaunchPhase.CHAT_DISPATCHED else LaunchPhase.DIRECT_DISPATCHED
        private set
    var sawDialog = false
        private set
    var sawCallScreen = false
        private set
    var fallbackAttempted = adaptive
        private set
    var pausedOnce = false
        private set

    fun onPause() {
        if (phase == LaunchPhase.DIRECT_DISPATCHED) pausedOnce = true
        if (phase == LaunchPhase.BOUNCE_CANDIDATE) cancel()
    }

    fun onResume(now: Long, enabled: Boolean): Boolean {
        if (phase != LaunchPhase.DIRECT_DISPATCHED || !pausedOnce) return false
        if (!enabled || now - startedAt > 1800 || fallbackAttempted || sawDialog || sawCallScreen) {
            cancel()
            return false
        }
        phase = LaunchPhase.BOUNCE_CANDIDATE
        return true
    }

    fun confirmBounce(foreground: Boolean, enabled: Boolean): Boolean {
        if (phase != LaunchPhase.BOUNCE_CANDIDATE) return false
        if (!foreground || !enabled || sawDialog || sawCallScreen || fallbackAttempted) {
            cancel()
            return false
        }
        fallbackAttempted = true
        phase = LaunchPhase.CHAT_DISPATCHED
        return true
    }

    fun onDialogSeen() {
        sawDialog = true
        complete()
    }

    fun onCallSeen() {
        sawCallScreen = true
        complete()
    }

    fun complete() {
        if (phase != LaunchPhase.CANCELLED) phase = LaunchPhase.COMPLETED
    }

    fun cancel() {
        if (phase != LaunchPhase.COMPLETED) phase = LaunchPhase.CANCELLED
    }
}

internal class BounceCache {
    private data class Entry(val repeated: Boolean, val until: Long)
    private val entries = mutableMapOf<String, Entry>()

    fun preferChat(number: String, now: Long, enabled: Boolean): Boolean {
        entries.values.removeAll { now >= it.until }
        return enabled && entries[number]?.repeated == true
    }

    fun record(number: String, now: Long) {
        val previous = entries[number]
        entries[number] = Entry(previous != null && now < previous.until, now + 600_000)
    }
}
