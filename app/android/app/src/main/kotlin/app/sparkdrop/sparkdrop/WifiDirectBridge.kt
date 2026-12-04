package app.sparkdrop.sparkdrop

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.wifi.WpsInfo
import android.net.wifi.p2p.WifiP2pConfig
import android.net.wifi.p2p.WifiP2pDevice
import android.net.wifi.p2p.WifiP2pInfo
import android.net.wifi.p2p.WifiP2pManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.plugin.common.MethodChannel

/**
 * Thin wrapper over [WifiP2pManager].
 *
 * SparkDrop never treats group membership as trust: the owner still shows a
 * QR ticket and the client still completes TLS + SAS. This class only brings
 * the IP link up and reports the group owner address.
 */
class WifiDirectBridge(private val activity: Activity) {
    private val manager = activity.getSystemService(WifiP2pManager::class.java)
    private val handler = Handler(Looper.getMainLooper())
    private var channel: WifiP2pManager.Channel? = null
    private var receiver: BroadcastReceiver? = null
    private var peers: List<WifiP2pDevice> = emptyList()
    private var info: WifiP2pInfo? = null

    val supported: Boolean
        get() = manager != null &&
            activity.packageManager.hasSystemFeature(PackageManager.FEATURE_WIFI_DIRECT)

    fun start() {
        if (channel != null || manager == null) return
        channel = manager.initialize(activity, activity.mainLooper, null)
        val filter = IntentFilter().apply {
            addAction(WifiP2pManager.WIFI_P2P_STATE_CHANGED_ACTION)
            addAction(WifiP2pManager.WIFI_P2P_PEERS_CHANGED_ACTION)
            addAction(WifiP2pManager.WIFI_P2P_CONNECTION_CHANGED_ACTION)
            addAction(WifiP2pManager.WIFI_P2P_THIS_DEVICE_CHANGED_ACTION)
        }
        val callback = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                when (intent.action) {
                    WifiP2pManager.WIFI_P2P_PEERS_CHANGED_ACTION -> requestPeers()
                    WifiP2pManager.WIFI_P2P_CONNECTION_CHANGED_ACTION ->
                        requestConnectionInfo()
                }
            }
        }
        receiver = callback
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            activity.registerReceiver(callback, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            activity.registerReceiver(callback, filter)
        }
    }

    fun stop() {
        receiver?.let {
            runCatching { activity.unregisterReceiver(it) }
        }
        receiver = null
        channel = null
        peers = emptyList()
        info = null
    }

    fun status(): Map<String, Any?> {
        if (!supported) return mapOf("supported" to false)
        start()
        return mapOf(
            "supported" to true,
            "connected" to (info?.groupFormed == true),
            "group_owner_address" to info?.groupOwnerAddress?.hostAddress,
            "is_group_owner" to (info?.isGroupOwner == true),
        )
    }

    fun create(result: MethodChannel.Result) {
        val channel = readyChannel() ?: return result.success(error("unsupported"))
        manager?.createGroup(
            channel,
            listener(result) {
                requestConnectionInfo()
                result.success(mapOf("ok" to true))
            },
        )
    }

    fun discover(timeoutMs: Int, result: MethodChannel.Result) {
        val channel = readyChannel() ?: return result.success(emptyList<Map<String, Any?>>())
        manager?.discoverPeers(
            channel,
            object : WifiP2pManager.ActionListener {
                override fun onSuccess() = Unit
                override fun onFailure(reason: Int) = Unit
            },
        )
        val until = SystemClock.elapsedRealtime() + timeoutMs.coerceIn(2000, 15000)
        // Poll requestPeers until the timeout; Android does not expose a
        // one-shot "discovery finished" callback.
        val poll = object : Runnable {
            override fun run() {
                requestPeers()
                if (SystemClock.elapsedRealtime() < until) {
                    handler.postDelayed(this, 1000)
                } else {
                    result.success(peers.map(::peerMap))
                }
            }
        }
        handler.postDelayed(poll, 1000)
    }

    fun connect(address: String, result: MethodChannel.Result) {
        val channel = readyChannel() ?: return result.success(error("unsupported"))
        val config = WifiP2pConfig().apply {
            deviceAddress = address
            wps.setup = WpsInfo.PBC
            groupOwnerIntent = 0
        }
        manager?.connect(
            channel,
            config,
            listener(result) {
                requestConnectionInfo()
                result.success(
                    mapOf(
                        "ok" to true,
                        "group_owner_address" to info?.groupOwnerAddress?.hostAddress,
                    ),
                )
            },
        )
    }

    fun remove(result: MethodChannel.Result) {
        val channel = readyChannel() ?: return result.success(false)
        manager?.removeGroup(
            channel,
            object : WifiP2pManager.ActionListener {
                override fun onSuccess() {
                    info = null
                    peers = emptyList()
                    result.success(true)
                }

                override fun onFailure(reason: Int) {
                    result.success(false)
                }
            },
        )
    }

    private fun readyChannel(): WifiP2pManager.Channel? {
        start()
        return channel
    }

    private fun requestPeers() {
        val channel = channel ?: return
        manager?.requestPeers(channel) { list ->
            peers = list.deviceList.toList()
        }
    }

    private fun requestConnectionInfo() {
        val channel = channel ?: return
        manager?.requestConnectionInfo(channel) { value ->
            info = value
        }
    }

    private fun peerMap(device: WifiP2pDevice): Map<String, Any?> = mapOf(
        "name" to device.deviceName,
        "address" to device.deviceAddress,
        "status" to device.status,
    )

    private fun listener(
        result: MethodChannel.Result,
        onSuccess: () -> Unit,
    ) = object : WifiP2pManager.ActionListener {
        override fun onSuccess() = onSuccess()

        override fun onFailure(reason: Int) {
            result.success(error("Wi-Fi Direct failed ($reason)"))
        }
    }

    private fun error(message: String): Map<String, Any?> =
        mapOf("ok" to false, "error" to message, "supported" to supported)
}
