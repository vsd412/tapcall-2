package com.tapcall

import java.io.ByteArrayOutputStream

/** A single MMS M-Send.req. WSP lengths are in bytes, including the SMIL and UTF-8 text. */
object FallMmsPdu {
    private class Buffer : ByteArrayOutputStream() {
        fun bytes(vararg values: Int) = values.forEach { write(it) }
        fun text(value: String) {
            require('\u0000' !in value)
            write(value.toByteArray(Charsets.UTF_8))
            write(0)
        }

        fun uintvar(value: Int) {
            require(value >= 0)
            var bits = 0
            while ((value ushr bits) > 127) bits += 7
            while (bits > 0) {
                write(((value ushr bits) and 127) or 128)
                bits -= 7
            }
            write(value and 127)
        }

        fun value(block: Buffer.() -> Unit) {
            val data = Buffer().apply(block)
            if (data.size() <= 30) write(data.size()) else {
                write(31)
                uintvar(data.size())
            }
            data.writeTo(this)
        }

        fun part(type: String, name: String, data: ByteArray) {
            val header = Buffer().apply {
                value {
                    if (type == "text/plain") write(0x83) else text(type)
                    write(0x85)
                    text(name)
                    if (type == "text/plain") bytes(0x81, 0xea)
                }
                bytes(0xc0, 0x22)
                text("<$name>")
                write(0x8e)
                text(name)
            }
            uintvar(header.size())
            uintvar(data.size)
            header.writeTo(this)
            write(data)
        }
    }

    fun encode(number: String, message: String, mp4: ByteArray, durationMs: Long, transaction: String): ByteArray {
        require(number.matches(Regex("[1-9][0-9]{5,14}")))
        require(transaction.matches(Regex("[A-Za-z0-9]{1,40}")))
        require(message.isNotBlank() && message.length <= 250)
        require(durationMs in 1..60000 && mp4.size in 16..4000000 &&
            String(mp4, 4, 4, Charsets.US_ASCII) == "ftyp")
        val smil = """<smil><head><layout><root-layout width="320" height="320"/>
            <region id="Video" left="0" top="0" width="320" height="240" fit="meet"/>
            <region id="Text" left="0" top="240" width="320" height="80"/>
            </layout></head><body><par dur="${durationMs}ms"><video src="clip.mp4" region="Video"/>
            <text src="notice.txt" region="Text"/></par></body></smil>""".trimIndent()
        return Buffer().apply {
            bytes(0x8c, 0x80, 0x98) // M-Send.req, transaction ID
            text(transaction)
            bytes(0x8d, 0x92, 0x89, 1, 0x81) // MMS 1.2, carrier inserts sender
            write(0x97)
            value {
                write(0xea)
                text("+$number/TYPE=PLMN")
            }
            bytes(0x8a, 0x80, 0x8f, 0x81, 0x86, 0x81, 0x90, 0x81)
            write(0x84)
            value {
                bytes(0xb3, 0x8a) // WAP multipart/related, start, type
                text("<slide.smil>")
                write(0x89)
                text("application/smil")
            }
            uintvar(3)
            part("application/smil", "slide.smil", smil.toByteArray())
            part("text/plain", "notice.txt", message.toByteArray())
            part("video/mp4", "clip.mp4", mp4)
        }.toByteArray()
    }
}
