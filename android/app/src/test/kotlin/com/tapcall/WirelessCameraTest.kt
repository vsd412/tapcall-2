package com.tapcall

import org.junit.Assert.*
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.io.OutputStream
import java.net.Socket
import java.nio.ByteBuffer
import javax.crypto.Cipher
import javax.crypto.Mac
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec

class WirelessCameraTest {
    @Test fun mmsCentreCanRejectAfterAndroidSuccess() {
        val prefix = byteArrayOf(0x8c.toByte(), 0x81.toByte(), 0x98.toByte()) +
            "T123".toByteArray() + byteArrayOf(0, 0x8d.toByte(), 0x92.toByte(), 0x92.toByte())
        val response = prefix + 0xe1.toByte()
        assertEquals(225, MmsConfirmation.response(response, "T123"))
        assertEquals("rejected", MmsConfirmation.outcome(true, 225))
        assertEquals("credit", MmsConfirmation.outcome(true, 235))
        assertEquals("accepted", MmsConfirmation.outcome(true, 128))
        assertEquals("failed", MmsConfirmation.outcome(false, 128))
        assertEquals("submitted", MmsConfirmation.outcome(true, null))
        assertNull(MmsConfirmation.response(response, "T999"))
        assertNull(MmsConfirmation.response(prefix, "T123"))
        assertNull(MmsConfirmation.response(byteArrayOf(0) + response, "T123"))
    }

    @Test fun pairingRequiresPrivateAddressAndFullCode() {
        for (s in listOf("0.0.0.0", "example.com", "8.8.8.8", "127.0.0.1","10.0.0.256")) {
            assertTrue(runCatching { ClipWire.address(s) }.isFailure)
        }
        assertEquals("192.168.1.9", ClipWire.address("192.168.1.9").hostAddress)
        assertEquals(16, ClipWire.key("aBcD ".repeat(8)).size)
        assertTrue(runCatching { ClipWire.key("abc") }.isFailure)
    }

    private val key = ByteArray(16)
    private val mp4 = ByteArray(20000).apply { "ftyp".toByteArray().copyInto(this, 4) }
    private fun tag(secret: ByteArray, body: ByteArray) = Mac.getInstance("HmacSHA256").run {
        init(SecretKeySpec(secret, "HmacSHA256"))
        doFinal(body)
    }

    private inner class Peer(val change: Int = 0): Socket() {
        val hello = "TCV1".toByteArray() + ByteArray(16)
        var source = ByteArrayInputStream(hello)
        override fun setSoTimeout(timeout: Int) {}
        override fun getInputStream() = object : InputStream() {
            override fun read() = source.read()
            override fun read(b: ByteArray, off: Int, len: Int) = source.read(b, off, minOf(511,len))
        }
        override fun getOutputStream(): OutputStream = object : ByteArrayOutputStream() {
            override fun write(b: ByteArray, off: Int, len: Int) {
                val transcript = hello + b.copyOfRange(0,17)
                fun derive(label: String) = tag(key,label.toByteArray()+transcript)
                assertArrayEquals(derive("client"), b.copyOfRange(17,49))
                val header = ByteBuffer.allocate(8).putInt(mp4.size).putInt(20000).array()
                val stream = Cipher.getInstance("AES/CTR/NoPadding")
                stream.init(Cipher.ENCRYPT_MODE, SecretKeySpec(derive("video").copyOf(16),"AES"),
                    IvParameterSpec(ByteArray(16)))
                val body = header + stream.doFinal(mp4)
                val packet = body + tag(derive("server"),body)
                if (change > 0) packet[change] = (packet[change].toInt() xor 1).toByte()
                source = ByteArrayInputStream(packet)
            }
        }
    }

    @Test fun acceptsOnlyAuthenticatedCompleteClips() {
        assertArrayEquals(mp4, ClipWire.receive(Peer(),key,100)!!.bytes)
        for (i in listOf(7, 1025, 20019)) {
            assertTrue(runCatching { ClipWire.receive(Peer(i),key,100) }.isFailure)
        }
        assertTrue(runCatching { ClipWire.receive(Peer(),key,100) { true } }.isFailure)
        assertTrue(runCatching { ClipWire.receive(Peer(),key,0) }.isFailure)
        assertTrue(runCatching { ClipWire.receive(Peer(),key,88) }.isFailure)
    }
}
