package com.tapcall

import io.flutter.plugin.common.MethodChannel

/** The debug-only bound service is the sole writer. No controller in release builds. */
internal object UsbShadow {
    var channel: MethodChannel? = null
    var forced: Boolean? = null
        set(value) {
            field = value
            channel?.invokeMethod("changed", value)
        }
}
