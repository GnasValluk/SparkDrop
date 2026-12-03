package app.sparkdrop.sparkdrop

import android.content.Context
import android.net.wifi.WifiManager

/**
 * Process-wide multicast lock.
 *
 * Discovery keeps running while a transfer service is alive, even if the
 * activity is recreated. The lock is released when the service stops.
 */
object MulticastLockHolder {
    private var lock: WifiManager.MulticastLock? = null

    fun acquire(context: Context) {
        if (lock?.isHeld == true) return
        val wifi = context.applicationContext.getSystemService(Context.WIFI_SERVICE)
            as? WifiManager ?: return
        lock = wifi.createMulticastLock("sparkdrop-discovery").apply {
            setReferenceCounted(false)
            acquire()
        }
    }

    fun release() {
        lock?.let { if (it.isHeld) it.release() }
        lock = null
    }
}
