package app.sparkdrop.sparkdrop

import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.NetworkCapabilities
import android.net.wifi.WifiManager
import android.os.Build
import android.provider.Settings
import java.net.Inet4Address
import java.net.Inet6Address

/**
 * Link metadata that Dart cannot read through `if_addrs` (SSID, band, channel
 * and the OS link rate) plus the system network panels SparkDrop opens instead
 * of toggling radios itself.
 */
object NetworkBridge {
    fun links(context: Context): List<Map<String, Any?>> {
        val manager = context.getSystemService(ConnectivityManager::class.java)
            ?: return emptyList()
        val network = manager.activeNetwork ?: return emptyList()
        val capabilities = manager.getNetworkCapabilities(network) ?: return emptyList()
        val properties = manager.getLinkProperties(network) ?: return emptyList()
        val interfaceName = properties.interfaceName ?: ""
        val kind = classify(capabilities, interfaceName)
        if (kind == "unknown") return emptyList()

        val wifi = context.applicationContext.getSystemService(WifiManager::class.java)
        val info = wifi?.connectionInfo
        val ssid = info?.ssid
            ?.takeUnless { it == WifiManager.UNKNOWN_SSID || it == "<unknown ssid>" }
            ?.trim('"')
            ?.takeIf { it.isNotEmpty() }
        val frequency = info?.frequency ?: 0
        val linkMbps = info?.linkSpeed?.takeIf { it > 0 }

        val address = bestAddress(properties)
        return listOf(
            buildMap {
                put("kind", kind)
                put("interface", interfaceName)
                put("address", address?.first?.hostAddress ?: "")
                put("prefix_len", address?.second ?: 0)
                if (linkMbps != null) put("link_mbps", linkMbps)
                if (ssid != null) put("ssid", ssid)
                if (frequency > 0) {
                    put("band_ghz", when {
                        frequency < 3000 -> 2.4
                        frequency < 5000 -> 5.0
                        else -> 6.0
                    })
                    put("channel", channelOf(frequency))
                }
            },
        )
    }

    fun openSettings(context: Context, target: String): Boolean {
        val intent = when (target) {
            "hotspot" -> Intent("android.settings.TETHER_SETTINGS")
            "usb" -> Intent(Settings.ACTION_WIRELESS_SETTINGS)
            "wifi" -> Intent(Settings.ACTION_WIFI_SETTINGS)
            else -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                Intent(Settings.Panel.ACTION_INTERNET_CONNECTIVITY)
            } else {
                Intent(Settings.ACTION_WIRELESS_SETTINGS)
            }
        }
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        return try {
            context.startActivity(intent)
            true
        } catch (_: Exception) {
            try {
                context.startActivity(
                    Intent(Settings.ACTION_WIRELESS_SETTINGS)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                )
                true
            } catch (_: Exception) {
                false
            }
        }
    }

    private fun classify(
        capabilities: NetworkCapabilities,
        interfaceName: String,
    ): String {
        val name = interfaceName.lowercase()
        return when {
            name.startsWith("p2p") -> "wifi_direct"
            name.startsWith("rndis") || name.startsWith("usb") -> "usb"
            name.startsWith("ap") || name.startsWith("swlan") -> "hotspot"
            name.startsWith("eth") -> "ethernet"
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "ethernet"
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_USB) -> "usb"
            else -> "unknown"
        }
    }

    private fun bestAddress(properties: LinkProperties): Pair<java.net.InetAddress, Int>? {
        val entries = properties.linkAddresses
        return (entries.firstOrNull {
            it.address is Inet4Address && !it.address.isLoopbackAddress
        } ?: entries.firstOrNull {
            it.address is Inet6Address && !it.address.isLoopbackAddress
        })?.let { it.address to it.prefixLength }
    }

    private fun channelOf(frequencyMhz: Int): Int {
        return when {
            frequencyMhz == 2484 -> 14
            frequencyMhz in 2412..2472 -> (frequencyMhz - 2407) / 5
            frequencyMhz in 5000..5895 -> (frequencyMhz - 5000) / 5
            frequencyMhz in 5955..7115 -> (frequencyMhz - 5950) / 5
            else -> 0
        }
    }
}
