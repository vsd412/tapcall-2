package com.tapcall

import org.junit.Assert.*
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.math.BigInteger
import java.net.Socket
import java.security.KeyFactory
import java.security.MessageDigest
import java.security.spec.MGF1ParameterSpec
import java.security.spec.RSAPublicKeySpec
import javax.crypto.Cipher
import javax.crypto.spec.OAEPParameterSpec
import javax.crypto.spec.PSource

class CameraEnrollmentTest {
    private class Camera(val change: Boolean = false) : Socket() {
        val request = ByteArrayOutputStream()
        var stream = ByteArrayInputStream(ByteArray(16) { it.toByte() })
        override fun getOutputStream() = request
        override fun getInputStream() = stream
        override fun setSoTimeout(timeout: Int) {}

        fun approve() {
            val data = request.toByteArray()
            assertEquals(260, data.size)
            assertEquals("TCP1", String(data, 0, 4))
            val modulus = BigInteger(1, data.copyOfRange(4, 260))
            val pk = KeyFactory.getInstance("RSA").generatePublic(
                RSAPublicKeySpec(modulus, BigInteger.valueOf(65537))
            )
            val cipher = Cipher.getInstance("RSA/ECB/OAEPPadding")
            cipher.init(Cipher.ENCRYPT_MODE, pk, OAEPParameterSpec(
                "SHA-256", "MGF1", MGF1ParameterSpec.SHA256, PSource.PSpecified.DEFAULT
            ))
            val nonce = ByteArray(16) { it.toByte() }
            if (change) nonce[0] = 5
            val digest = MessageDigest.getInstance("SHA-256").digest(data + nonce)
            stream = ByteArrayInputStream(cipher.doFinal(digest + ByteArray(16) { it.toByte() }))
        }
    }

    @Test fun matchingSessionOnly() {
        val phone = Camera()
        val attempt = CameraEnrollment.begin("192.168.1.2", phone)
        assertTrue(attempt.label.matches(Regex("[A-F0-9]{5}-[A-F0-9]{5}")))
        phone.approve()
        assertEquals("000102030405060708090a0b0c0d0e0f", attempt.receive())
        val other = Camera(true)
        val retry = CameraEnrollment.begin("192.168.1.2", other)
        assertNotEquals(attempt.label, retry.label)
        other.approve()
        assertTrue(runCatching { retry.receive() }.isFailure)
    }

    @Test fun noApprovalNeverReturnsAKey() {
        val phone = Camera()
        val attempt = CameraEnrollment.begin("192.168.1.2", phone)
        assertTrue(runCatching { attempt.receive() }.isFailure)
    }
}
