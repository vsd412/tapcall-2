package com.tapcall

import java.io.Closeable
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** A byte stream carried over the camera's USB CDC data interface. */
interface CameraPort : Closeable {
    fun write(data: ByteArray)
    fun read(length: Int): ByteArray
}

class CameraWire(private val port: CameraPort) {
    private fun header(command: Int, length: Int) = ByteBuffer.allocate(6)
        .order(ByteOrder.LITTLE_ENDIAN).put(0x30).put(command.toByte()).putInt(length).array()
    private fun query(command: Int, length: Int): ByteArray {
        port.write(header(command, length))
        return port.read(length)
    }
    private fun int(command: Int) = ByteBuffer.wrap(query(command, 4)).order(ByteOrder.LITTLE_ENDIAN).int

    fun start(id: String, seconds: Int, suspects: Boolean, trial: Boolean) {
        require(id.matches(Regex("[a-f0-9]{32}")) && seconds in listOf(5, 10))
        check(query(0x8d, 4).contentEquals(byteArrayOf(-86,-69,-18,-1)))
        check(int(0x87) == 0) { "busy" }
        if (int(0xa4) != 0) {
            // The user explicitly started a session. Leave the built-in launcher.
            port.write(header(0x11, 1) + byteArrayOf(3))
            Thread.sleep(1500)
            check(int(0xa4) == 0) { "busy" }
        }
        output()
        fun flag(on: Boolean) = if (on) "True" else "False"
        val code = ("TC_SESSION='$id'\nTC_PRE=$seconds\nTC_SUSPECTS=${flag(suspects)}\n" +
            "TC_TRIAL=${flag(trial)}\nexec(open('/sdcard/tapcall_phone.py').read())\n").toByteArray()
        port.write(header(0x05, code.size))
        Thread.sleep(30)
        port.write(code)
    }

    fun stop() = port.write(header(0x06, 0))
    fun running() = int(0x87) != 0
    fun output(): String {
        val n = int(0x8e)
        check(n in 0..65536)
        return if (n == 0) "" else String(query(0x8f, n), Charsets.US_ASCII)
    }

    fun clip(info: CameraEvent.File): ByteArray {
        require(info.name.matches(Regex("[0-9]{5,8}-(fall|suspect|test)\\.mp4")))
        require(info.size in 16..MAX_SIZE)
        val result = ByteArray(info.size)
        val path = "/data/tapcall/${info.name}\u0000".toByteArray()
        var offset = 0
        while (offset < result.size) {
            val n = minOf(8192, result.size - offset)
            val request = ByteBuffer.allocate(8).order(ByteOrder.LITTLE_ENDIAN)
                .putInt(offset).putInt(n).array() + path
            port.write(header(0xa7, request.size) + request)
            val reply = ByteBuffer.wrap(port.read(12)).order(ByteOrder.LITTLE_ENDIAN)
            if (reply.int != 0 || reply.int != n || reply.int != result.size) throw IOException("Short clip")
            port.read(n).copyInto(result, offset)
            offset += n
        }
        check(String(result, 4, 4, Charsets.US_ASCII) == "ftyp")
        return result
    }

    companion object { const val MAX_SIZE = 4_000_000 }
}

sealed class CameraEvent {
    object Ready : CameraEvent()
    object End : CameraEvent()
    data class Signal(val id: String, val kind: String) : CameraEvent()
    data class Missing(val id: String) : CameraEvent()
    data class File(val id: String, val name: String, val size: Int, val ms: Long) : CameraEvent()
}

/** Accept only fresh, ordered events from the current, explicitly started camera run. */
class CameraFrames(private val session: String, private val trial: Boolean, private val suspects: Boolean) {
    private var tail = ""
    private var ready = false
    private var ended = false
    private var sequence = 0
    private var kind = ""

    fun feed(chunk: String): List<CameraEvent> {
        val lines = (tail + chunk).split('\n')
        tail = lines.last()
        require(tail.length <= 4096)
        return lines.dropLast(1).mapNotNull { parse(it.trimEnd('\r')) }
    }

    private fun parse(line: String): CameraEvent? {
        if (ended || !line.startsWith("TC1 $session ")) return null
        val row = line.removePrefix("TC1 $session ").split(' ')
        if (row == listOf("READY") && !ready) {
            ready = true
            return CameraEvent.Ready
        }
        if (!ready) return null
        if (row == listOf("END")) {
            ended = true
            return CameraEvent.End
        }
        val n = row.getOrNull(1)?.toIntOrNull() ?: return null
        val id = "$session-$n"
        if (row.size == 3 && row[0] == "EVENT") {
            val next = row[2]
            if (trial && next != "test" || !trial && next != "fall" && !(suspects && next == "suspect")) return null
            if (n != sequence + 1 && !(n == sequence && kind == "suspect" && next == "fall")) return null
            sequence = n
            kind = next
            return CameraEvent.Signal(id, kind)
        }
        if (n != sequence || kind.isEmpty()) return null
        if (row.size == 2 && row[0] == "MISSING") {
            kind = ""
            return CameraEvent.Missing(id)
        }
        if (row.size != 5 || row[0] != "CLIP" ||
            !row[2].matches(Regex("[0-9]{5,8}-$kind\\.mp4"))) return null
        val length = row[3].toIntOrNull() ?: return null
        val ms = row[4].toLongOrNull() ?: return null
        kind = ""
        if (length !in 16..CameraWire.MAX_SIZE || ms !in 1..60000) return CameraEvent.Missing(id)
        return CameraEvent.File(id, row[2], length, ms)
    }
}
