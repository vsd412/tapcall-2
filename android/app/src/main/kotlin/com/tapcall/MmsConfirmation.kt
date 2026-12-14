package com.tapcall

/** Read the mandatory prefix of M-Send.conf only. Never scan unrelated binary data for a status. */
object MmsConfirmation {
    fun response(data: ByteArray?, transaction: String): Int? {
        if (data == null || data.size < 9) return null
        var i = 0
        fun next() = data.getOrNull(i++)?.toInt()?.and(255)
        if (next() != 0x8c || next() != 0x81 || next() != 0x98) return null
        if (data[i].toInt() and 255 == 0x7f) i++
        for (b in transaction.toByteArray()) if (next() != b.toInt()) return null
        if (next() != 0 || next() != 0x8d || (next() ?: 0) < 128 || next() != 0x92) return null
        return next()?.takeIf { it >= 128 }
    }

    fun outcome(ok: Boolean, response: Int?) = when {
        response == 0xeb -> "credit"
        response != null && response != 0x80 -> "rejected"
        !ok -> "failed"
        response == 0x80 -> "accepted"
        else -> "submitted"
    }
}
