package com.smartswitch.smart_switch

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.net.wifi.WifiManager
import android.net.wifi.WifiNetworkSpecifier
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PatternMatcher
import io.flutter.plugin.common.MethodChannel

class WifiController(context: Context) {
    private val appContext = context.applicationContext
    private val nsd = appContext.getSystemService(Context.NSD_SERVICE) as NsdManager
    private val network = appContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
    private val wifi = appContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
    private val handler = Handler(Looper.getMainLooper())
    private var discovery: NsdManager.DiscoveryListener? = null
    private var pendingDiscovery: MethodChannel.Result? = null
    private var setupCallback: ConnectivityManager.NetworkCallback? = null
    private var pendingSetup: MethodChannel.Result? = null
    private var multicastLock: WifiManager.MulticastLock? = null

    fun findSwitch(result: MethodChannel.Result) {
        if (pendingDiscovery != null) {
            result.error("busy", "Switch search is already running.", null)
            return
        }
        pendingDiscovery = result
        try {
            multicastLock = wifi.createMulticastLock("smart_switch_mdns").apply {
                setReferenceCounted(false)
                acquire()
            }
            val listener = discoveryListener()
            discovery = listener
            nsd.discoverServices(SERVICE_TYPE, NsdManager.PROTOCOL_DNS_SD, listener)
            handler.postDelayed({ finishDiscovery(null) }, 10000)
        } catch (_: SecurityException) {
            finishDiscovery(null, "Allow local network access to find the switch.")
        } catch (_: IllegalArgumentException) {
            finishDiscovery(null, "Could not search this Wi-Fi network.")
        }
    }

    fun joinSetupNetwork(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 29) {
            result.error("android_version", "Setup by app needs Android 10 or newer.", null)
            return
        }
        leaveSetupNetwork()
        pendingSetup = result

        try {
            val specifier = WifiNetworkSpecifier.Builder()
                .setSsidPattern(PatternMatcher(SETUP_PREFIX, PatternMatcher.PATTERN_PREFIX))
                .build()
            val request = NetworkRequest.Builder()
                .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
                .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                .setNetworkSpecifier(specifier)
                .build()
            val callback = object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(available: Network) {
                    network.bindProcessToNetwork(available)
                    val reply = pendingSetup
                    pendingSetup = null
                    reply?.success(true)
                }

                override fun onUnavailable() {
                    val reply = pendingSetup
                    pendingSetup = null
                    reply?.error("wifi_setup", "Could not join the switch setup network.", null)
                    leaveSetupNetwork()
                }

                override fun onLost(lost: Network) {
                    if (network.boundNetworkForProcess == lost) {
                        network.bindProcessToNetwork(null)
                    }
                }
            }
            setupCallback = callback
            network.requestNetwork(request, callback)
        } catch (_: SecurityException) {
            pendingSetup = null
            result.error("permission", "Allow nearby Wi-Fi access to join setup.", null)
        } catch (_: IllegalArgumentException) {
            pendingSetup = null
            result.error("wifi_setup", "Could not request the setup network.", null)
        }
    }

    fun leaveSetupNetwork() {
        network.bindProcessToNetwork(null)
        val callback = setupCallback
        setupCallback = null
        if (callback != null) {
            try {
                network.unregisterNetworkCallback(callback)
            } catch (_: IllegalArgumentException) {
                // The system may already have removed this network.
            }
        }
        pendingSetup?.error("cancelled", "Setup network was closed.", null)
        pendingSetup = null
    }

    fun close() {
        finishDiscovery(null, "Search ended.")
        leaveSetupNetwork()
    }

    private fun discoveryListener() = object : NsdManager.DiscoveryListener {
        override fun onDiscoveryStarted(serviceType: String) = Unit
        override fun onDiscoveryStopped(serviceType: String) = Unit

        override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {
            finishDiscovery(null, "Could not search for the switch.")
        }

        override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) = Unit

        override fun onServiceFound(service: NsdServiceInfo) {
            if (service.serviceType.startsWith(SERVICE_TYPE)) {
                nsd.resolveService(service, object : NsdManager.ResolveListener {
                    override fun onResolveFailed(service: NsdServiceInfo, errorCode: Int) = Unit

                    override fun onServiceResolved(found: NsdServiceInfo) {
                        finishDiscovery(found.host?.hostAddress)
                    }
                })
            }
        }

        override fun onServiceLost(service: NsdServiceInfo) = Unit
    }

    private fun finishDiscovery(address: String?, error: String? = null) {
        val result = pendingDiscovery ?: return
        pendingDiscovery = null
        discovery?.let {
            try {
                nsd.stopServiceDiscovery(it)
            } catch (_: IllegalArgumentException) {
                // Search already stopped.
            }
        }
        discovery = null
        multicastLock?.let { if (it.isHeld) it.release() }
        multicastLock = null
        when {
            error != null -> result.error("wifi_search", error, null)
            address != null -> result.success(address)
            else -> result.error("not_found", "No Smart Switch found on this Wi-Fi network.", null)
        }
    }

    companion object {
        private const val SERVICE_TYPE = "_smartswitch._tcp."
        private const val SETUP_PREFIX = "SmartSwitch-Setup-"
    }
}
