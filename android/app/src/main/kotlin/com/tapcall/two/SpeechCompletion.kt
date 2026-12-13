package com.tapcall.two

/** Main-thread ownership of the one captioned utterance in the flush-only queue. */
internal class SpeechCompletion {
    private var activeId: String? = null
    private var callback: ((Boolean) -> Unit)? = null

    fun track(id: String, reply: (Boolean) -> Unit) {
        cancel()
        activeId = id
        callback = reply
    }

    fun cancel() = finish(activeId, false)

    fun finish(id: String?, completed: Boolean) {
        if (id == null || id != activeId) return
        val reply = callback
        activeId = null
        callback = null
        reply?.invoke(completed)
    }
}
