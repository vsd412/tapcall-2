package org.motionstudy.live

import android.net.LocalServerSocket
import android.net.LocalSocket
import android.os.Build
import android.os.Handler
import android.os.Looper
import com.tapcall.FallModelWeights
import org.json.JSONObject
import java.io.IOException
import java.lang.ref.WeakReference
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

/** One process-local listener. Only Android's USB debugging bridge can subscribe.
 * The service owns sensor access and immediately closes the stream on disconnect. */
internal object UsbStream {
    private val main = Handler(Looper.getMainLooper())
    @Volatile private var owner = WeakReference<LiveService>(null)
    private var listening = false

    fun listen(screen: LiveService) {
        owner = WeakReference(screen)
        if (listening) return
        listening = true
        thread(isDaemon = true, name = "Motion USB") {
            try {
                val server = LocalServerSocket("org.motionstudy.live.v2")
                try {
                    while (true) {
                        server.accept().use { socket ->
                            try {
                                val uid = socket.peerCredentials.uid
                                val activity = owner.get()
                                if (activity != null && (uid == 2000 || uid == 0)) {
                                    session(activity, Client(socket))
                                }
                            } catch (_: IOException) { /* USB disconnected */ }
                        }
                    }
                } finally {
                    server.close()
                }
            } catch (_: IOException) {
                main.post {
                    listening = false
                    owner.get()?.unavailable()
                }
            }
        }
    }

    fun leave(screen: LiveService) {
        if (owner.get() === screen) owner.clear()
    }

    class Client(private val socket: LocalSocket) {
        private val queue = ArrayBlockingQueue<String>(50)
        @Volatile var open = true
            private set

        fun send(line: String) {
            if (open && !queue.offer(line)) close()
        }

        fun close() {
            open = false
            runCatching { socket.shutdownInput() }
            runCatching { socket.shutdownOutput() }
            queue.clear()
        }

        fun input() = socket.inputStream

        fun write() {
            val out = socket.outputStream.bufferedWriter()
            out.write("[\"motion-v2\",${JSONObject.quote(Build.MODEL)},${FallModelWeights.version}]\n")
            out.flush()
            while (open) {
                val line = queue.poll(250, TimeUnit.MILLISECONDS) ?: continue
                out.write(line)
                out.newLine()
                out.flush()
            }
        }
    }

    private fun session(screen: LiveService, client: Client) {
        try {
            main.post {
                if (owner.get() === screen && client.open) screen.attach(client) else client.close()
            }
            thread(isDaemon = true, name = "Motion controls") {
                try {
                    val input = client.input()
                    while (client.open) {
                        val code = input.read()
                        if (code < 0 || code.toChar() !in "LMHTtAa") break
                        main.post { if (client.open) screen.command(client, code.toChar()) }
                    }
                } catch (_: IOException) { /* USB disconnected */ }
                finally { client.close() }
            }
            client.write()
        } finally {
            client.close()
            main.post { screen.detach(client) }
        }
    }
}
