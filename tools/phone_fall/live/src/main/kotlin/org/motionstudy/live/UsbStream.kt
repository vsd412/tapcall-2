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
 * The activity owns sensor access and immediately closes the stream on pause. */
internal object UsbStream {
    private val main = Handler(Looper.getMainLooper())
    @Volatile private var foreground = WeakReference<LiveActivity>(null)
    private var listening = false

    fun listen(screen: LiveActivity) {
        foreground = WeakReference(screen)
        if (listening) return
        listening = true
        thread(isDaemon = true, name = "Motion USB") {
            try {
                val server = LocalServerSocket("org.motionstudy.live.v1")
                try {
                    while (true) {
                        server.accept().use { socket ->
                            try {
                                val uid = socket.peerCredentials.uid
                                val activity = foreground.get()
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
                    foreground.get()?.unavailable()
                }
            }
        }
    }

    fun leave(screen: LiveActivity) {
        if (foreground.get() === screen) foreground.clear()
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
            out.write("[\"motion-v1\",${JSONObject.quote(Build.MODEL)},${FallModelWeights.version}]\n")
            out.flush()
            while (open) {
                val line = queue.poll(250, TimeUnit.MILLISECONDS) ?: continue
                out.write(line)
                out.newLine()
                out.flush()
            }
        }
    }

    private fun session(screen: LiveActivity, client: Client) {
        try {
            main.post {
                if (foreground.get() === screen && client.open) screen.attach(client) else client.close()
            }
            thread(isDaemon = true, name = "Motion controls") {
                try {
                    val input = client.input()
                    while (client.open) {
                        val code = input.read()
                        if (code < 0 || code.toChar() !in "RLMHSB") break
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
