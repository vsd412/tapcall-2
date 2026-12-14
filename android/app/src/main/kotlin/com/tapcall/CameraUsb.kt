package com.tapcall

import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbDeviceConnection
import android.hardware.usb.UsbEndpoint
import android.hardware.usb.UsbManager
import java.io.IOException

/** Only the control and data interfaces of the camera. Leave its other functions alone. */
class CameraUsb private constructor(
    private val connection: UsbDeviceConnection,
    private val input: UsbEndpoint,
    private val output: UsbEndpoint
) : CameraPort {
    companion object {
        fun find(manager: UsbManager) = manager.deviceList.values.singleOrNull {
            it.vendorId == 0x1209 && it.productId == 0xabd1
        }

        fun open(manager: UsbManager, device: UsbDevice): CameraUsb {
            val interfaces = (0 until device.interfaceCount).map(device::getInterface)
            val control = interfaces.first { it.interfaceClass == UsbConstants.USB_CLASS_COMM }
            val data = interfaces.first { it.interfaceClass == UsbConstants.USB_CLASS_CDC_DATA }
            fun endpoint(dir: Int) = (0 until data.endpointCount).map(data::getEndpoint)
                .first { it.type == UsbConstants.USB_ENDPOINT_XFER_BULK && it.direction == dir }
            val usb = manager.openDevice(device) ?: throw IOException("Camera unavailable")
            try {
                check(usb.claimInterface(control, true) && usb.claimInterface(data, true))
                val speed = byteArrayOf(0x60, 0xe3.toByte(), 0x16, 0, 0, 0, 8)
                check(usb.controlTransfer(0x21, 0x20, 0, control.id, speed, speed.size, 1200) == speed.size)
                check(usb.controlTransfer(0x21, 0x22, 1, control.id, null, 0, 1200) >= 0)
                Thread.sleep(600)
                return CameraUsb(usb, endpoint(UsbConstants.USB_DIR_IN), endpoint(UsbConstants.USB_DIR_OUT))
            } catch (e: Exception) {
                usb.close()
                throw e
            }
        }
    }

    private val buffer = ByteArray(16384)
    private var pos = 0
    private var end = 0

    override fun write(data: ByteArray) {
        var offset = 0
        while (offset < data.size) {
            val n = connection.bulkTransfer(output, data, offset, data.size - offset, 3000)
            if (n <= 0) throw IOException("USB write")
            offset += n
        }
    }

    override fun read(length: Int): ByteArray {
        val out = ByteArray(length)
        var offset = 0
        while (offset < length) {
            if (pos == end) {
                end = connection.bulkTransfer(input, buffer, minOf(buffer.size, length - offset), 3500)
                pos = 0
                if (end <= 0) throw IOException("USB read")
            }
            val n = minOf(end - pos, length - offset)
            buffer.copyInto(out, offset, pos, pos + n)
            pos += n
            offset += n
        }
        return out
    }

    override fun close() = connection.close()
}
