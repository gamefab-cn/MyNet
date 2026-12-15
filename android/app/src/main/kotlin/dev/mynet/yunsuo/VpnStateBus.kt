package dev.mynet.yunsuo

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel

/**
 * Thread-safe event bus forwarding VPN state and libbox logs to Flutter.
 */
object VpnStateBus {
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    var isRunning: Boolean = false
        private set

    @Volatile
    var lastError: String? = null
        private set

    @Volatile
    var activeProfileName: String = ""
        private set

    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    fun attachSink(sink: EventChannel.EventSink?) {
        eventSink = sink
        if (sink != null) {
            emitState(isRunning, lastError)
        }
    }

    fun updateState(running: Boolean, error: String? = null, profileName: String? = null) {
        isRunning = running
        lastError = error
        if (profileName != null) {
            activeProfileName = profileName
        }
        emitState(running, error)
    }

    fun emitLog(message: String) {
        if (message.isBlank()) return
        val payload = mapOf(
            "type" to "log",
            "message" to message,
        )
        postEvent(payload)
    }

    private fun emitState(running: Boolean, error: String?) {
        val payload = hashMapOf<String, Any?>(
            "type" to "state",
            "running" to running,
            "profileName" to activeProfileName,
        )
        if (!error.isNullOrBlank()) {
            payload["error"] = error
        }
        postEvent(payload)
    }

    private fun postEvent(payload: Map<String, Any?>) {
        val sink = eventSink ?: return
        if (Looper.myLooper() == Looper.getMainLooper()) {
            sink.success(payload)
        } else {
            mainHandler.post {
                eventSink?.success(payload)
            }
        }
    }
}
