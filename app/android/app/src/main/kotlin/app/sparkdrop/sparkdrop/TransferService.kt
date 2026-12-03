package app.sparkdrop.sparkdrop

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.ServiceCompat

/**
 * Keeps the SparkDrop process in the foreground while transfers run.
 *
 * The Rust node and the Flutter engine live in the same process, so a
 * foreground service is enough to stop Android from freezing or reclaiming the
 * process when the screen turns off. The notification text is driven from Dart.
 */
class TransferService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onCreate() {
        super.onCreate()
        val power = getSystemService(Context.POWER_SERVICE) as? PowerManager
        wakeLock = power?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "sparkdrop:transfer")?.apply {
            setReferenceCounted(false)
            acquire()
        }
        MulticastLockHolder.acquire(this)
    }

    override fun onDestroy() {
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
        MulticastLockHolder.release()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
                stopSelf()
                return START_NOT_STICKY
            }
            else -> {
                val title = intent?.getStringExtra(EXTRA_TITLE) ?: "SparkDrop"
                val text = intent?.getStringExtra(EXTRA_TEXT) ?: ""
                ensureChannel(this)
                ServiceCompat.startForeground(
                    this,
                    NOTIFICATION_ID,
                    build(this, title, text),
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
                    } else {
                        0
                    },
                )
            }
        }
        return START_STICKY
    }

    companion object {
        const val CHANNEL_ID = "sparkdrop_transfers"
        const val NOTIFICATION_ID = 0x5D01
        private const val ACTION_START = "app.sparkdrop.sparkdrop.action.START"
        private const val ACTION_STOP = "app.sparkdrop.sparkdrop.action.STOP"
        private const val EXTRA_TITLE = "title"
        private const val EXTRA_TEXT = "text"

        fun ensureChannel(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val manager = context.getSystemService(NotificationManager::class.java) ?: return
            if (manager.getNotificationChannel(CHANNEL_ID) != null) return
            val channel = NotificationChannel(
                CHANNEL_ID,
                "SparkDrop transfers",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "Keeps transfers running in the background"
                setShowBadge(false)
            }
            manager.createNotificationChannel(channel)
        }

        fun start(context: Context, title: String, text: String) {
            ensureChannel(context)
            val intent = Intent(context, TransferService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_TITLE, title)
                putExtra(EXTRA_TEXT, text)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun update(context: Context, title: String, text: String) {
            ensureChannel(context)
            val manager = NotificationManagerCompat.from(context)
            if (!manager.areNotificationsEnabled()) return
            try {
                manager.notify(NOTIFICATION_ID, build(context, title, text))
            } catch (_: SecurityException) {
                // Missing POST_NOTIFICATIONS on Android 13+; the service still runs.
            }
        }

        fun notify(context: Context, title: String, body: String) {
            ensureChannel(context)
            val manager = NotificationManagerCompat.from(context)
            if (!manager.areNotificationsEnabled()) return
            val notification = build(context, title, body, ongoing = false)
            try {
                manager.notify(title.hashCode(), notification)
            } catch (_: SecurityException) {
                // Best effort only.
            }
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, TransferService::class.java))
        }

        private fun build(
            context: Context,
            title: String,
            text: String,
            ongoing: Boolean = true,
        ): Notification {
            val launch = context.packageManager
                .getLaunchIntentForPackage(context.packageName)
                ?.addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
            val pending = launch?.let {
                PendingIntent.getActivity(
                    context,
                    0,
                    it,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                )
            }
            val builder = NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_stat_sparkdrop)
                .setContentTitle(title)
                .setContentText(text)
                .setOnlyAlertOnce(true)
                .setOngoing(ongoing)
                .setPriority(NotificationCompat.PRIORITY_LOW)
                .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            if (pending != null) builder.setContentIntent(pending)
            return builder.build()
        }
    }
}
