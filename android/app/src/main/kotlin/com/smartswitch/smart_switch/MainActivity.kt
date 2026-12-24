package com.smartswitch.smart_switch

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private lateinit var ble: BleController
    private lateinit var wifi: WifiController
    private lateinit var notifications: NotificationController
    private var permissionResult: MethodChannel.Result? = null
    private var permissionAction: (() -> Unit)? = null
    private var permissionReason = "Nearby device permission was not granted."

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ble = BleController(this)
        wifi = WifiController(this)
        notifications = NotificationController(this)
        notifications.createChannel()

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "smart_switch/ble")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "scan" -> withBluetoothPermission(result) { ble.scan(result) }
                    "connect" -> {
                        val address = call.argument<String>("address")
                        if (address == null) {
                            result.error("device", "Device address is missing.", null)
                        } else {
                            withBluetoothPermission(result) { ble.connect(address, result) }
                        }
                    }
                    "setRelay" -> {
                        val isOn = call.argument<Boolean>("isOn")
                        if (isOn == null) {
                            result.error("command", "Relay state is missing.", null)
                        } else {
                            withBluetoothPermission(result) { ble.setRelay(isOn, result) }
                        }
                    }
                    "readConfig" -> withBluetoothPermission(result) { ble.readConfig(result) }
                    "writeConfig" -> {
                        val json = call.argument<String>("json")
                        if (json == null) {
                            result.error("config", "Settings are missing.", null)
                        } else {
                            withBluetoothPermission(result) { ble.writeConfig(json, result) }
                        }
                    }
                    "writeTimer" -> {
                        val json = call.argument<String>("json")
                        if (json == null) {
                            result.error("timer", "Timer command is missing.", null)
                        } else {
                            withBluetoothPermission(result) { ble.writeTimer(json, result) }
                        }
                    }
                    "disconnect" -> {
                        ble.disconnect()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "smart_switch/ble_events")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    ble.listen(events)
                }

                override fun onCancel(arguments: Any?) {
                    ble.listen(null)
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "smart_switch/wifi")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "findSwitch" -> withWifiPermission(result, localNetwork = true) {
                        wifi.findSwitch(result)
                    }
                    "joinSetupNetwork" -> withWifiPermission(result) {
                        wifi.joinSetupNetwork(result)
                    }
                    "leaveSetupNetwork" -> {
                        wifi.leaveSetupNetwork()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "smart_switch/rules")
            .setMethodCallHandler { call, result ->
                val store = getSharedPreferences("smart_switch", MODE_PRIVATE)
                when (call.method) {
                    "loadRules" -> result.success(store.getString("rules", "[]"))
                    "saveRules" -> {
                        val json = call.argument<String>("json")
                        if (json == null) {
                            result.error("rules", "Rule list is missing.", null)
                        } else {
                            store.edit().putString("rules", json).apply()
                            result.success(true)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "smart_switch/notifications")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestPermission" -> {
                        if (Build.VERSION.SDK_INT >= 33) {
                            requestPermissionsIfNeeded(
                                result,
                                listOf(Manifest.permission.POST_NOTIFICATIONS),
                                "Allow notifications for switch events.",
                            ) {
                                notifications.createChannel()
                                result.success(true)
                            }
                        } else {
                            result.success(true)
                        }
                    }
                    "show" -> {
                        val id = call.argument<Int>("id") ?: 0
                        val title = call.argument<String>("title")
                        val text = call.argument<String>("text")
                        if (title == null || text == null) {
                            result.error("notification", "Notification text is missing.", null)
                        } else {
                            result.success(notifications.show(id, title, text))
                        }
                    }
                    "clearOffline" -> {
                        notifications.clear(303)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun withBluetoothPermission(result: MethodChannel.Result, action: () -> Unit) {
        val permissions = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            arrayOf(
                Manifest.permission.BLUETOOTH_SCAN,
                Manifest.permission.BLUETOOTH_CONNECT,
            )
        } else {
            arrayOf(Manifest.permission.ACCESS_FINE_LOCATION)
        }

        requestPermissionsIfNeeded(
            result,
            permissions.toList(),
            "Allow Nearby devices to use Bluetooth.",
            action,
        )
    }

    private fun withWifiPermission(
        result: MethodChannel.Result,
        localNetwork: Boolean = false,
        action: () -> Unit,
    ) {
        val permissions = mutableListOf<String>()
        if (Build.VERSION.SDK_INT >= 33) {
            permissions.add(Manifest.permission.NEARBY_WIFI_DEVICES)
        } else {
            permissions.add(Manifest.permission.ACCESS_FINE_LOCATION)
        }
        if (localNetwork && Build.VERSION.SDK_INT >= 37) {
            permissions.add("android.permission.ACCESS_LOCAL_NETWORK")
        }
        requestPermissionsIfNeeded(
            result,
            permissions,
            "Allow nearby Wi-Fi access to use the switch.",
            action,
        )
    }

    private fun requestPermissionsIfNeeded(
        result: MethodChannel.Result,
        permissions: List<String>,
        reason: String,
        action: () -> Unit,
    ) {
        if (permissions.all { checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }) {
            action()
            return
        }
        if (permissionResult != null) {
            result.error("permission_busy", "Bluetooth permission request is already open.", null)
            return
        }

        permissionResult = result
        permissionAction = action
        permissionReason = reason
        requestPermissions(permissions.toTypedArray(), BLUETOOTH_PERMISSION_REQUEST)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != BLUETOOTH_PERMISSION_REQUEST) return

        val result = permissionResult
        val action = permissionAction
        val reason = permissionReason
        permissionResult = null
        permissionAction = null
        permissionReason = "Nearby device permission was not granted."
        if (grantResults.isNotEmpty() && grantResults.all { it == PackageManager.PERMISSION_GRANTED }) {
            action?.invoke()
        } else {
            result?.error("permission", reason, null)
        }
    }

    override fun onDestroy() {
        if (::ble.isInitialized) ble.disconnect()
        if (::wifi.isInitialized) wifi.close()
        super.onDestroy()
    }

    companion object {
        private const val BLUETOOTH_PERMISSION_REQUEST = 41
    }
}
