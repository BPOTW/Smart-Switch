package com.smartswitch.smart_switch

import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothProfile
import android.bluetooth.BluetoothManager
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

class BleController(private val context: Context) {
    private val manager = context.getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager
    private val adapter = manager.adapter
    private val handler = Handler(Looper.getMainLooper())
    private var eventSink: EventChannel.EventSink? = null
    private var gatt: BluetoothGatt? = null
    private var relay: BluetoothGattCharacteristic? = null
    private var status: BluetoothGattCharacteristic? = null
    private var config: BluetoothGattCharacteristic? = null
    private var timers: BluetoothGattCharacteristic? = null
    private var pendingConnect: MethodChannel.Result? = null
    private var pendingWrite: MethodChannel.Result? = null
    private var pendingRead: MethodChannel.Result? = null
    private val notifyQueue = ArrayDeque<BluetoothGattCharacteristic>()

    fun listen(sink: EventChannel.EventSink?) {
        eventSink = sink
    }

    fun scan(result: MethodChannel.Result) {
        val scanner = adapter?.bluetoothLeScanner
        if (adapter == null || scanner == null || !adapter.isEnabled) {
            result.error("bluetooth_off", "Turn Bluetooth on and try again.", null)
            return
        }

        val filter = ScanFilter.Builder()
            .setServiceUuid(ParcelUuid(SERVICE_ID))
            .build()
        val settings = ScanSettings.Builder()
            .setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY)
            .build()

        try {
            scanner.startScan(listOf(filter), settings, scanCallback)
            result.success(true)
            handler.postDelayed({
                try {
                    scanner.stopScan(scanCallback)
                } catch (_: SecurityException) {
                    // Permission may have been removed while the scan was running.
                }
                send(mapOf("type" to "scanDone"))
            }, 8000)
        } catch (error: SecurityException) {
            result.error("permission", "Bluetooth permission was not granted.", null)
        }
    }

    fun connect(address: String, result: MethodChannel.Result) {
        val device = try {
            adapter?.getRemoteDevice(address)
        } catch (_: IllegalArgumentException) {
            null
        }
        if (device == null) {
            result.error("device", "Could not find that switch.", null)
            return
        }

        disconnect()
        pendingConnect = result
        send(mapOf("type" to "connection", "state" to "connecting"))
        try {
            gatt = device.connectGatt(context, false, callback, BluetoothDevice.TRANSPORT_LE)
        } catch (error: SecurityException) {
            pendingConnect = null
            result.error("permission", "Bluetooth permission was not granted.", null)
        }
    }

    fun setRelay(isOn: Boolean, result: MethodChannel.Result) {
        val connection = gatt
        val characteristic = relay
        if (connection == null || characteristic == null) {
            result.error("not_connected", "Connect to the switch first.", null)
            return
        }
        if (pendingWrite != null) {
            result.error("busy", "Wait for the current command to finish.", null)
            return
        }

        // Send text digits because the ESP32 BLE code reads this value as a String
        val value = if (isOn) "1".toByteArray() else "0".toByteArray()
        try {
            pendingWrite = result
            if (Build.VERSION.SDK_INT >= 33) {
                val started = connection.writeCharacteristic(
                    characteristic,
                    value,
                    BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT,
                ) == android.bluetooth.BluetoothStatusCodes.SUCCESS
                if (!started) finishWrite(false)
            } else {
                characteristic.writeType = BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
                characteristic.value = value
                if (!connection.writeCharacteristic(characteristic)) finishWrite(false)
            }
        } catch (error: SecurityException) {
            pendingWrite = null
            result.error("permission", "Bluetooth permission was not granted.", null)
        }
    }

    fun readConfig(result: MethodChannel.Result) {
        val connection = gatt
        val characteristic = config
        if (connection == null || characteristic == null) {
            result.error("not_connected", "Connect to the switch first.", null)
            return
        }
        if (pendingRead != null || pendingWrite != null) {
            result.error("busy", "Wait for the current Bluetooth action to finish.", null)
            return
        }
        pendingRead = result
        try {
            if (!connection.readCharacteristic(characteristic)) {
                finishRead(null)
            }
        } catch (_: SecurityException) {
            pendingRead = null
            result.error("permission", "Bluetooth permission was not granted.", null)
        }
    }

    fun writeConfig(value: String, result: MethodChannel.Result) {
        writeText(config, value, result)
    }

    fun writeTimer(value: String, result: MethodChannel.Result) {
        writeText(timers, value, result)
    }

    private fun writeText(
        characteristic: BluetoothGattCharacteristic?,
        text: String,
        result: MethodChannel.Result,
    ) {
        val connection = gatt
        if (connection == null || characteristic == null) {
            result.error("not_connected", "Connect to the switch first.", null)
            return
        }
        if (pendingWrite != null || pendingRead != null) {
            result.error("busy", "Wait for the current Bluetooth action to finish.", null)
            return
        }
        try {
            pendingWrite = result
            characteristic.writeType = BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
            characteristic.value = text.toByteArray(Charsets.UTF_8)
            if (!connection.writeCharacteristic(characteristic)) finishWrite(false)
        } catch (_: SecurityException) {
            pendingWrite = null
            result.error("permission", "Bluetooth permission was not granted.", null)
        }
    }

    fun disconnect() {
        try {
            gatt?.disconnect()
            gatt?.close()
        } catch (_: SecurityException) {
            // Closing a connection is safe to ignore if permission was removed.
        }
        gatt = null
        relay = null
        status = null
        config = null
        timers = null
        pendingConnect?.error("cancelled", "Connection was closed.", null)
        pendingConnect = null
        pendingRead?.error("cancelled", "Bluetooth connection was closed.", null)
        pendingRead = null
        pendingWrite?.error("cancelled", "Bluetooth connection was closed.", null)
        pendingWrite = null
        send(
            mapOf(
                "type" to "connection",
                "state" to "disconnected",
                "reason" to "manual",
            ),
        )
    }

    private val scanCallback = object : ScanCallback() {
        override fun onScanResult(callbackType: Int, result: ScanResult) {
            val device = result.device
            val name = result.scanRecord?.deviceName ?: device.name ?: "Smart Switch"
            val item = mapOf(
                "type" to "device",
                "name" to name,
                "address" to device.address,
                "rssi" to result.rssi,
            )
            send(item)
        }

        override fun onScanFailed(errorCode: Int) {
            send(mapOf("type" to "scanFailed", "code" to errorCode))
        }
    }

    private val callback = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(connection: BluetoothGatt, code: Int, state: Int) {
            if (state == BluetoothProfile.STATE_CONNECTED) {
                send(mapOf("type" to "connection", "state" to "connecting"))
                connection.discoverServices()
            } else if (state == BluetoothProfile.STATE_DISCONNECTED) {
                send(mapOf("type" to "connection", "state" to "disconnected"))
                if (pendingConnect != null) {
                    pendingConnect?.error("connection", "Could not connect to the switch.", code)
                    pendingConnect = null
                }
                pendingRead?.error("connection", "Bluetooth connection was lost.", null)
                pendingRead = null
                pendingWrite?.error("connection", "Bluetooth connection was lost.", null)
                pendingWrite = null
                connection.close()
                if (gatt == connection) gatt = null
                relay = null
                status = null
                config = null
                timers = null
            }
        }

        override fun onServicesDiscovered(connection: BluetoothGatt, code: Int) {
            val service = connection.getService(SERVICE_ID)
            relay = service?.getCharacteristic(RELAY_ID)
            status = service?.getCharacteristic(STATUS_ID)
            config = service?.getCharacteristic(CONFIG_ID)
            timers = service?.getCharacteristic(TIMERS_ID)
            if (code != BluetoothGatt.GATT_SUCCESS || relay == null || status == null ||
                config == null || timers == null
            ) {
                pendingConnect?.error("service", "The switch BLE service was not found.", null)
                pendingConnect = null
                disconnect()
                return
            }

            notifyQueue.clear()
            // Status contains relay state too, so only this needs updates
            notifyQueue.add(status!!)
            enableNextNotification(connection)
        }

        override fun onDescriptorWrite(
            connection: BluetoothGatt,
            descriptor: BluetoothGattDescriptor,
            code: Int,
        ) {
            if (code != BluetoothGatt.GATT_SUCCESS) {
                failConnect("Could not turn on switch updates.")
                return
            }
            enableNextNotification(connection)
        }

        @Deprecated("Used on Android versions before 13")
        override fun onCharacteristicChanged(
            connection: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
        ) {
            handleValue(characteristic, characteristic.value ?: byteArrayOf())
        }

        override fun onCharacteristicChanged(
            connection: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            value: ByteArray,
        ) {
            handleValue(characteristic, value)
        }

        @Deprecated("Used on Android versions before 13")
        override fun onCharacteristicRead(
            connection: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            code: Int,
        ) {
            if (code == BluetoothGatt.GATT_SUCCESS) {
                handleRead(characteristic, characteristic.value ?: byteArrayOf(), code)
            } else {
                handleRead(characteristic, byteArrayOf(), code)
            }
        }

        override fun onCharacteristicRead(
            connection: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            value: ByteArray,
            code: Int,
        ) {
            handleRead(characteristic, value, code)
        }

        override fun onCharacteristicWrite(
            connection: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            code: Int,
        ) {
            finishWrite(code == BluetoothGatt.GATT_SUCCESS)
        }
    }

    private fun enableNextNotification(connection: BluetoothGatt) {
        val characteristic = if (notifyQueue.isEmpty()) null else notifyQueue.removeFirst()
        if (characteristic == null) {
            try {
                val relayValue = relay
                if (relayValue == null) {
                    failConnect("Could not find the relay state.")
                } else if (!connection.readCharacteristic(relayValue)) {
                    failConnect("Could not read the relay state.")
                }
            } catch (_: SecurityException) {
                pendingConnect?.error("permission", "Bluetooth permission was not granted.", null)
                pendingConnect = null
            }
            return
        }

        try {
            connection.setCharacteristicNotification(characteristic, true)
            val descriptor = characteristic.getDescriptor(CLIENT_CONFIG_ID)
            if (descriptor == null) {
                failConnect("The switch does not support status updates.")
                return
            }
            if (Build.VERSION.SDK_INT >= 33) {
                val started = connection.writeDescriptor(
                    descriptor,
                    BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE,
                ) == android.bluetooth.BluetoothStatusCodes.SUCCESS
                if (!started) {
                    failConnect("Could not turn on switch updates.")
                }
            } else {
                descriptor.value = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                if (!connection.writeDescriptor(descriptor)) {
                    failConnect("Could not turn on switch updates.")
                }
            }
        } catch (error: SecurityException) {
            failConnect("Bluetooth permission was not granted.")
        }
    }

    private fun failConnect(message: String) {
        pendingConnect?.error("notify", message, null)
        pendingConnect = null
        send(mapOf("type" to "connection", "state" to "disconnected"))
    }

    private fun handleValue(characteristic: BluetoothGattCharacteristic, value: ByteArray) {
        if (characteristic.uuid == RELAY_ID && value.isNotEmpty()) {
            send(mapOf("type" to "relay", "isOn" to (value[0].toInt() != 0)))
        } else if (characteristic.uuid == STATUS_ID) {
            send(mapOf("type" to "status", "json" to value.toString(Charsets.UTF_8)))
        }
    }

    private fun handleRead(
        characteristic: BluetoothGattCharacteristic,
        value: ByteArray,
        code: Int,
    ) {
        if (characteristic.uuid == CONFIG_ID) {
            if (code == BluetoothGatt.GATT_SUCCESS) {
                finishRead(value.toString(Charsets.UTF_8))
            } else {
                finishRead(null)
            }
        } else if (code == BluetoothGatt.GATT_SUCCESS) {
            handleValue(characteristic, value)
            if (characteristic.uuid == RELAY_ID && pendingConnect != null) {
                pendingConnect?.success(true)
                pendingConnect = null
                send(mapOf("type" to "connection", "state" to "connected"))
            }
        } else if (characteristic.uuid == RELAY_ID && pendingConnect != null) {
            pendingConnect?.error("read", "Could not read the relay state.", null)
            pendingConnect = null
            send(mapOf("type" to "connection", "state" to "disconnected"))
        }
    }

    private fun finishRead(value: String?) {
        val result = pendingRead ?: return
        pendingRead = null
        if (value == null) {
            result.error("read", "Could not read switch settings.", null)
        } else {
            result.success(value)
        }
    }

    private fun finishWrite(ok: Boolean) {
        val result = pendingWrite ?: return
        pendingWrite = null
        if (ok) result.success(true) else result.error("write", "Could not send the switch command.", null)
    }

    private fun send(event: Map<String, Any>) {
        handler.post { eventSink?.success(event) }
    }

    companion object {
        private val SERVICE_ID = UUID.fromString("4fafc201-1fb5-459e-8fcc-c5c9c331914b")
        private val RELAY_ID = UUID.fromString("beb5483e-36e1-4688-b7f5-ea07361b26a8")
        private val STATUS_ID = UUID.fromString("a1e8f5b2-4c11-4d32-9a10-7c2b8d9e0f01")
        private val CONFIG_ID = UUID.fromString("c3d2b1a0-5f6e-4d3c-9b8a-706050403020")
        private val TIMERS_ID = UUID.fromString("e7f8a9b0-1c2d-4e3f-8a9b-010203040506")
        private val CLIENT_CONFIG_ID = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")
    }
}
