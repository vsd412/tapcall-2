package com.tapcall

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import java.io.DataInputStream
import java.io.File
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Socket
import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.Mac
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec

/** Authenticated, single-event transfer. The peer never takes a path or remote command. */
object ClipWire {
    fun address(ip: String): InetAddress {
        val fields = ip.split('.')
        require(fields.size == 4)
        val bytes = fields.map {
            require(it.matches(Regex("0|[1-9][0-9]{0,2}")) && it.toInt() <= 255)
            it.toInt().toByte()
        }.toByteArray()
        return InetAddress.getByAddress(bytes).also { require(it.isSiteLocalAddress) }
    }

    fun key(code: String): ByteArray {
        val hex = code.replace(" ", "").lowercase()
        require(hex.matches(Regex("[a-f0-9]{32}")))
        return ByteArray(16) { hex.substring(it*2, it*2+2).toInt(16).toByte() }
    }

    private fun mac(secret: ByteArray) = Mac.getInstance("HmacSHA256").apply {
        init(SecretKeySpec(secret, "HmacSHA256"))
    }

    fun receive(socket: Socket, secret: ByteArray, score: Int,
                cancelled: () -> Boolean = { false }): ClipApproval.Attachment? {
        require(secret.size == 16 && score in listOf(0, 1, 100, 255))
        socket.soTimeout = 2500
        val stream = DataInputStream(socket.getInputStream())
        val challenge = ByteArray(20).also { stream.readFully(it) }
        require(String(challenge, 0, 4, Charsets.US_ASCII) == "TCV1")
        val client = byteArrayOf(score.toByte()) + ByteArray(16).also { SecureRandom().nextBytes(it) }
        fun derive(label: String) = mac(secret).doFinal(label.toByteArray() + challenge + client)
        socket.getOutputStream().write(client + derive("client"))
        socket.soTimeout = if (score == 0) 3000 else 24000
        val check = mac(derive("server"))
        val header = ByteArray(8).also { stream.readFully(it) }
        check.update(header)
        val buffer = java.nio.ByteBuffer.wrap(header)
        val size = buffer.int
        val ms = buffer.int.toLong()
        require((size == 0 && ms in 0..1) ||
            (score != 0 && size in 16..CameraWire.MAX_SIZE && ms in 1..60000))
        socket.soTimeout = 3000
        val bytes = ByteArray(size)
        var offset = 0
        while (offset < size) {
            check(!cancelled())
            val n = minOf(size-offset, 8192)
            stream.readFully(bytes, offset, n)
            check.update(bytes, offset, n)
            offset += n
        }
        val tag = ByteArray(32).also { stream.readFully(it) }
        require(MessageDigest.isEqual(check.doFinal(), tag))
        if (score == 0) {
            require(size == 0 && ms == 0L)
            return null
        }
        require(size != 0 && !cancelled())
        val aes = Cipher.getInstance("AES/CTR/NoPadding")
        aes.init(Cipher.DECRYPT_MODE, SecretKeySpec(derive("video").copyOf(16), "AES"),
            IvParameterSpec(ByteArray(16)))
        val movie = aes.doFinal(bytes)
        require(String(movie, 4, 4, Charsets.US_ASCII) == "ftyp")
        return ClipApproval.Attachment(movie, ms)
    }
}

class CameraWifi(private val context: Context) {
    private val storage = File(context.filesDir, "camera-pair")
    @Volatile private var active: Socket? = null
    private var enrollment: CameraEnrollment? = null
    private var generation = 0L

    @Synchronized private fun saved() = runCatching {
        val lines = storage.readLines()
        ClipWire.address(lines[0])
        ClipWire.key(lines[1])
        lines
    }.getOrNull()

    fun address() = saved()?.first().orEmpty()

    @Synchronized fun forget() {
        cancelEnrollment()
        cancel()
        check(!storage.exists() || storage.delete())
    }

    // Verify an existing pairing or move it to a new LAN address.
    fun pair(ip: String) {
        val previous = saved() ?: error("unpaired")
        transfer(ip, previous[1], 0) { false }
        synchronized(this) {
            check(saved() == previous)
            if (ip != previous[0]) store(ip, previous[1])
        }
    }

    private fun store(ip: String, key: String) {
        val temp = File(context.filesDir, "camera-pair.tmp")
        temp.writeText(ip + "\n" + key)
        check(temp.renameTo(storage))
    }

    @Synchronized fun cancelEnrollment(label: String? = null) {
        if (label != null && enrollment?.label != label) return
        generation++
        enrollment?.close()
        enrollment = null
    }

    fun request(ip: String): String {
        val address = ClipWire.address(ip)
        val token = synchronized(this) {
            check(saved() == null)
            cancelEnrollment()
            generation
        }
        val socket = wifiSocket()
        try {
            socket.connect(InetSocketAddress(address, 39463), 2000)
            val attempt = CameraEnrollment.begin(ip, socket)
            synchronized(this) {
                check(token == generation && saved() == null)
                enrollment = attempt
            }
            return attempt.label
        } catch (e: Exception) {
            socket.close()
            throw e
        }
    }

    fun finishEnrollment(label: String) {
        val attempt = synchronized(this) {
            checkNotNull(enrollment?.takeIf { it.label == label })
        }
        try {
            val secret = attempt.receive()
            transfer(attempt.ip, secret, 0) { false }
            synchronized(this) {
                check(enrollment === attempt && saved() == null)
                store(attempt.ip, secret)
            }
        } finally {
            synchronized(this) {
                if (enrollment === attempt) cancelEnrollment()
            }
        }
    }

    fun cancel() { runCatching { active?.close() } }

    fun fetch(score: Int, cancelled: () -> Boolean): ClipApproval.Attachment {
        val pair = saved() ?: error("unpaired")
        return transfer(pair[0], pair[1], score, cancelled) ?: error("missing")
    }

    @Suppress("DEPRECATION")
    private fun wifiSocket(): Socket {
        val manager = context.getSystemService(ConnectivityManager::class.java)
        val wifi = manager.allNetworks.firstOrNull {
            manager.getNetworkCapabilities(it)?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
        } ?: error("wifi")
        return wifi.socketFactory.createSocket()
    }

    private fun transfer(ip: String, code: String, score: Int, cancelled: () -> Boolean): ClipApproval.Attachment? {
        val address = ClipWire.address(ip)
        val secret = ClipWire.key(code)
        wifiSocket().use { socket ->
            if (score != 0) active = socket
            try {
                check(!cancelled())
                socket.connect(InetSocketAddress(address, 39462), 1800)
                return ClipWire.receive(socket, secret, score, cancelled)
            } finally {
                if (active === socket) active = null
            }
        }
    }
}
