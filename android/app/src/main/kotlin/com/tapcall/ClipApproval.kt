package com.tapcall

/** A cancellation or submission consumes this event permanently. */
class ClipApproval(val id: String, val recipient: String, var kind: String, val created: Long) {
    data class Attachment(val bytes: ByteArray, val ms: Long)
    private var approved = false
    private var attachment: Attachment? = null
    var closed = false
        private set

    fun allow(number: String, send: Boolean) {
        if (closed) return
        if (send && number == recipient && number.matches(Regex("[1-9][0-9]{5,14}"))) {
            approved = true
        } else close()
    }

    fun attach(file: CameraEvent.File, data: ByteArray) {
        if (!closed && file.id == id && file.name.endsWith("-$kind.mp4") && data.size == file.size) {
            attachment = Attachment(data, file.ms)
        }
    }

    fun take(now: Long): Attachment? {
        if (now - created !in 0..90000L) close()
        if (closed || !approved || kind !in listOf("fall", "suspect")) return null
        val result = attachment ?: return null
        close()
        return result
    }

    fun close() {
        closed = true
        attachment = null
    }
}
