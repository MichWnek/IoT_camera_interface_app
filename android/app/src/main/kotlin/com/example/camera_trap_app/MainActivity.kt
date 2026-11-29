package com.example.camera_trap_app

import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    /** Set while the app's traffic is tied to Wi-Fi; see [bindToWifi]. */
    private var wifiCallback: ConnectivityManager.NetworkCallback? = null

    private val connectivity: ConnectivityManager
        get() = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // lib/data/stream/wifi_network.dart is the other end.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "camera_trap/wifi")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "bind" -> {
                        bindToWifi()
                        result.success(null)
                    }
                    "unbind" -> {
                        unbind()
                        result.success(null)
                    }
                    "openSettings" -> {
                        startActivity(Intent(Settings.ACTION_WIFI_SETTINGS))
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Sends all of the app's network traffic over Wi-Fi, also a Wi-Fi without
     * internet such as the camera's hotspot. Without this, Android keeps
     * mobile data as the default network while the Wi-Fi has no internet,
     * and requests to the camera (192.168.4.1) never reach it.
     *
     * Applies to whichever Wi-Fi the phone is on, now or after joining one
     * later. Asking for the network also keeps Android from dropping the
     * camera's hotspot for having no internet. Bluetooth isn't affected.
     */
    private fun bindToWifi() {
        unbind()
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            // Requests ask for internet by default; the hotspot has none.
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .build()
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                connectivity.bindProcessToNetwork(network)
            }

            override fun onLost(network: Network) {
                if (connectivity.boundNetworkForProcess == network) {
                    connectivity.bindProcessToNetwork(null)
                }
            }
        }
        wifiCallback = callback
        connectivity.requestNetwork(request, callback)
    }

    /** Back to Android's choice of network. */
    private fun unbind() {
        wifiCallback?.let { connectivity.unregisterNetworkCallback(it) }
        wifiCallback = null
        connectivity.bindProcessToNetwork(null)
    }

    override fun onDestroy() {
        unbind()
        super.onDestroy()
    }
}
