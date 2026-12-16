package com.netbuddy.netbuddy_customer_app

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.wifi.WifiManager
import android.os.Build
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.net.Inet4Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Socket
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val channelName = "com.netbuddy.customer/network"
    private val ioExecutor = Executors.newCachedThreadPool()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getNetworkInfo" -> {
                        result.success(readWifiNetworkInfo())
                    }
                    "checkRouterReachable" -> {
                        val gatewayIp = call.argument<String>("gatewayIp")
                        if (gatewayIp.isNullOrBlank()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        ioExecutor.execute {
                            val reachable = isRouterReachable(gatewayIp)
                            runOnUiThread { result.success(reachable) }
                        }
                    }
                    "openWifiSettings" -> {
                        val intent = Intent(Settings.ACTION_WIFI_SETTINGS).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(true)
                    }
                    "startForegroundService" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                            ContextCompat.checkSelfPermission(
                                this,
                                Manifest.permission.POST_NOTIFICATIONS,
                            ) != PackageManager.PERMISSION_GRANTED
                        ) {
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                4101,
                            )
                        }
                        val sessionId = call.argument<String>("sessionId") ?: ""
                        val gatewayIp = call.argument<String>("gatewayIp") ?: ""
                        NetBuddyForegroundService.start(this, sessionId, gatewayIp)
                        result.success(true)
                    }
                    "stopForegroundService" -> {
                        NetBuddyForegroundService.stop(this)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        ioExecutor.shutdownNow()
        super.onDestroy()
    }

    private fun readWifiNetworkInfo(): Map<String, Any?> {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        var isWifiConnected = false
        var hasInternet = false
        var gatewayIp: String? = null
        var localIp: String? = null

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            @Suppress("DEPRECATION")
            val networks = cm.allNetworks
            for (network in networks) {
                val caps = cm.getNetworkCapabilities(network) ?: continue
                if (!caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) continue

                isWifiConnected = true
                hasInternet = caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
                    caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)

                val linkProps = cm.getLinkProperties(network)
                if (linkProps != null) {
                    for (route in linkProps.routes) {
                        val gw = route.gateway
                        if (route.isDefaultRoute && gw is Inet4Address && !gw.isAnyLocalAddress) {
                            gatewayIp = gw.hostAddress
                            break
                        }
                    }
                    if (gatewayIp == null) {
                        for (route in linkProps.routes) {
                            val gw = route.gateway
                            if (gw is Inet4Address && !gw.isAnyLocalAddress && isPrivateIpv4(gw)) {
                                gatewayIp = gw.hostAddress
                                break
                            }
                        }
                    }
                    for (addr in linkProps.linkAddresses) {
                        val inet = addr.address
                        if (inet is Inet4Address && !inet.isLoopbackAddress) {
                            localIp = inet.hostAddress
                            break
                        }
                    }
                }
                break
            }
        }

        if (isWifiConnected && gatewayIp == null) {
            gatewayIp = readLegacyDhcpGateway()
        }

        return mapOf(
            "wifiConnected" to isWifiConnected,
            "hasInternet" to hasInternet,
            "gatewayIp" to gatewayIp,
            "localIp" to localIp,
        )
    }

    @Suppress("DEPRECATION")
    private fun readLegacyDhcpGateway(): String? {
        val wifiManager = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            ?: return null
        val gwInt = wifiManager.dhcpInfo?.gateway ?: 0
        if (gwInt == 0) return null
        val bytes = byteArrayOf(
            (gwInt and 0xff).toByte(),
            (gwInt shr 8 and 0xff).toByte(),
            (gwInt shr 16 and 0xff).toByte(),
            (gwInt shr 24 and 0xff).toByte(),
        )
        val addr = InetAddress.getByAddress(bytes)
        return if (addr is Inet4Address && isPrivateIpv4(addr)) addr.hostAddress else null
    }

    private fun isRouterReachable(gatewayIp: String): Boolean {
        return try {
            val addr = InetAddress.getByName(gatewayIp)
            if (addr !is Inet4Address || !isPrivateIpv4(addr)) return false
            for (port in intArrayOf(80, 443)) {
                try {
                    Socket().use { socket ->
                        socket.connect(InetSocketAddress(addr, port), 2500)
                        return true
                    }
                } catch (_: Exception) {
                    // Try next permitted router admin port.
                }
            }
            false
        } catch (_: Exception) {
            false
        }
    }

    private fun isPrivateIpv4(addr: Inet4Address): Boolean {
        val b = addr.address
        val first = b[0].toInt() and 0xff
        val second = b[1].toInt() and 0xff
        return first == 10 ||
            (first == 192 && second == 168) ||
            (first == 172 && second in 16..31)
    }
}
