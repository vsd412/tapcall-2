package com.tapcall

import java.io.DataInputStream
import java.net.Socket
import java.security.KeyPairGenerator
import java.security.MessageDigest
import java.security.PrivateKey
import java.security.interfaces.RSAPublicKey
import java.security.spec.MGF1ParameterSpec
import javax.crypto.Cipher
import javax.crypto.spec.OAEPParameterSpec
import javax.crypto.spec.PSource

/** An ephemeral phone key. Only the camera's physical button can release the reply. */
internal class CameraEnrollment private constructor(
    val ip: String, private val socket: Socket, private val privateKey: PrivateKey,
    private val digest: ByteArray
) {
    val label = hex(digest.copyOf(5)).uppercase().chunked(5).joinToString("-")

    fun close() { runCatching { socket.close() } }

    fun receive(): String {
        socket.soTimeout = 49000
        val ciphertext = ByteArray(256)
        DataInputStream(socket.getInputStream()).readFully(ciphertext)
        val cipher = Cipher.getInstance("RSA/ECB/OAEPPadding")
        cipher.init(Cipher.DECRYPT_MODE, privateKey, OAEPParameterSpec(
            "SHA-256", "MGF1", MGF1ParameterSpec.SHA256, PSource.PSpecified.DEFAULT
        ))
        val message = cipher.doFinal(ciphertext)
        require(message.size == 48 && MessageDigest.isEqual(message.copyOf(32), digest))
        return hex(message.copyOfRange(32, 48))
    }

    companion object {
        private fun hex(bytes: ByteArray) = bytes.joinToString("") {
            (it.toInt() and 255).toString(16).padStart(2, '0')
        }

        fun begin(ip: String, socket: Socket): CameraEnrollment {
            val keys = KeyPairGenerator.getInstance("RSA").apply { initialize(2048) }.generateKeyPair()
            val publicKey = keys.public as RSAPublicKey
            check(publicKey.publicExponent.toInt() == 65537 && publicKey.modulus.bitLength() == 2048)
            val request = "TCP1".toByteArray() + publicKey.modulus.toByteArray().copyOfRange(1, 257)
            socket.soTimeout = 3500
            socket.getOutputStream().write(request)
            val nonce = ByteArray(16)
            DataInputStream(socket.getInputStream()).readFully(nonce)
            val digest = MessageDigest.getInstance("SHA-256").digest(request + nonce)
            return CameraEnrollment(ip, socket, keys.private, digest)
        }
    }
}
