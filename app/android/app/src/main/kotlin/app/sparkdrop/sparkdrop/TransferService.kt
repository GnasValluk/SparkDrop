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
 * Keeps the SparkDrop process in the foreground while transfers run and owns
 * the four notification channels used by the app.
 *
 * - `sparkdrop_offers`: high importance, sound/vibration for incoming offers.
 * - `sparkdrop_pairing`: high importance for pairing confirmation requests.
 * - `sparkdrop_results`: default importance for started/completed/failed
 *   transfers and pairing results.
 * - `sparkdrop_transfers`: low importance progress notification owned by this
 *   service.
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
                ensureChannels(this)
                ServiceCompat.startForeground(
                    this,
                    NOTIFICATION_ID,
                    build(
                        context = this,
                        channel = TRANSFERS_CHANNEL_ID,
                        title = title,
                        text = text,
                        ongoing = true,
                        type = "progress",
                        route = "/transfers",
                        requestCode = NOTIFICATION_ID,
                    ),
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
        const val TRANSFERS_CHANNEL_ID = "sparkdrop_transfers"
        const val OFFERS_CHANNEL_ID = "sparkdrop_offers"
        const val PAIRING_CHANNEL_ID = "sparkdrop_pairing"
        const val RESULTS_CHANNEL_ID = "sparkdrop_results"
        const val NOTIFICATION_ID = 0x5D01
        const val GROUP_EVENTS = "app.sparkdrop.sparkdrop.events"
        private const val ACTION_START = "app.sparkdrop.sparkdrop.action.START"
        private const val ACTION_STOP = "app.sparkdrop.sparkdrop.action.STOP"
        private const val EXTRA_TITLE = "title"
        private const val EXTRA_TEXT = "text"

        /** Event notification ids so clearEvents() leaves the foreground alone. */
        private val eventIds = mutableSetOf<Int>()

        fun ensureChannels(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val manager = context.getSystemService(NotificationManager::class.java) ?: return
            if (manager.getNotificationChannel(TRANSFERS_CHANNEL_ID) == null) {
                manager.createNotificationChannel(
                    NotificationChannel(
                        TRANSFERS_CHANNEL_ID,
                        "Transfer progress",
                        NotificationManager.IMPORTANCE_LOW,
                    ).apply {
                        description = "Keeps transfers running in the background"
                        setShowBadge(false)
                    },
                )
            }
            if (manager.getNotificationChannel(OFFERS_CHANNEL_ID) == null) {
                manager.createNotificationChannel(
                    NotificationChannel(
                        OFFERS_CHANNEL_ID,
                        "Incoming offers",
                        NotificationManager.IMPORTANCE_HIGH,
                    ).apply {
                        description = "A nearby device wants to send files"
                        enableVibration(true)
                    },
                )
            }
            if (manager.getNotificationChannel(PAIRING_CHANNEL_ID) == null) {
                manager.createNotificationChannel(
                    NotificationChannel(
                        PAIRING_CHANNEL_ID,
                        "Pairing requests",
                        NotificationManager.IMPORTANCE_HIGH,
                    ).apply {
                        description = "A nearby device needs the pairing code confirmed"
                        enableVibration(true)
                    },
                )
            }
            if (manager.getNotificationChannel(RESULTS_CHANNEL_ID) == null) {
                manager.createNotificationChannel(
                    NotificationChannel(
                        RESULTS_CHANNEL_ID,
                        "Transfer results",
                        NotificationManager.IMPORTANCE_DEFAULT,
                    ).apply {
                        description = "Started, completed, failed and paired events"
                    },
                )
            }
        }

        /** Backwards-compatible alias used by older call sites. */
        fun ensureChannel(context: Context) = ensureChannels(context)

        fun start(context: Context, title: String, text: String) {
            ensureChannels(context)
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
            ensureChannels(context)
            val manager = NotificationManagerCompat.from(context)
            if (!manager.areNotificationsEnabled()) return
            try {
                manager.notify(
                    NOTIFICATION_ID,
                    build(
                        context = context,
                        channel = TRANSFERS_CHANNEL_ID,
                        title = title,
                        text = text,
                        ongoing = true,
                        type = "progress",
                        route = "/transfers",
                        requestCode = NOTIFICATION_ID,
                    ),
                )
            } catch (_: SecurityException) {
                // Missing POST_NOTIFICATIONS on Android 13+; the service still runs.
            }
        }

        fun notify(
            context: Context,
            title: String,
            body: String,
            type: String = "info",
            route: String? = null,
            id: String? = null,
        ) {
            ensureChannels(context)
            val manager = NotificationManagerCompat.from(context)
            if (!manager.areNotificationsEnabled()) return
            val channel = when (type) {
                "offer" -> OFFERS_CHANNEL_ID
                "pairing" -> PAIRING_CHANNEL_ID
                "started", "completed", "failed", "paired" -> RESULTS_CHANNEL_ID
                else -> RESULTS_CHANNEL_ID
            }
            val key = id?.takeIf { it.isNotBlank() } ?: "$type:$title"
            var notificationId = key.hashCode()
            if (notificationId == NOTIFICATION_ID) notificationId += 1
            val notification = build(
                context = context,
                channel = channel,
                title = title,
                text = body,
                ongoing = false,
                type = type,
                route = route,
                requestCode = notificationId,
            )
            try {
                manager.notify(notificationId, notification)
                synchronized(eventIds) { eventIds.add(notificationId) }
            } catch (_: SecurityException) {
                // Best effort only.
            }
        }

        /** Cancels every event notification, leaving the foreground one alone. */
        fun clearEvents(context: Context) {
            val manager =
                context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            synchronized(eventIds) {
                for (id in eventIds) manager?.cancel(id)
                eventIds.clear()
            }
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, TransferService::class.java))
        }

        private fun build(
            context: Context,
            channel: String,
            title: String,
            text: String,
            ongoing: Boolean,
            type: String,
            route: String?,
            requestCode: Int,
        ): Notification {
            val launch = context.packageManager
                .getLaunchIntentForPackage(context.packageName)
                ?.apply {
                    addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                    if (!route.isNullOrEmpty()) putExtra("route", route)
                    putExtra("notification_type", type)
                }
            val pending = launch?.let {
                PendingIntent.getActivity(
                    context,
                    requestCode,
                    it,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                )
            }

            val priority = when (type) {
                "offer", "pairing" -> NotificationCompat.PRIORITY_HIGH
                "failed" -> NotificationCompat.PRIORITY_DEFAULT
                "progress" -> NotificationCompat.PRIORITY_LOW
                else -> NotificationCompat.PRIORITY_DEFAULT
            }
            val category = when (type) {
                "offer", "pairing" -> NotificationCompat.CATEGORY_MESSAGE
                "progress" -> NotificationCompat.CATEGORY_PROGRESS
                else -> NotificationCompat.CATEGORY_STATUS
            }

            val builder = NotificationCompat.Builder(context, channel)
                .setSmallIcon(R.drawable.ic_stat_sparkdrop)
                .setContentTitle(title)
                .setContentText(text)
                .setOnlyAlertOnce(ongoing)
                .setOngoing(ongoing)
                .setAutoCancel(!ongoing)
                .setPriority(priority)
                .setCategory(category)
            if (!ongoing) {
                builder
                    .setGroup(GROUP_EVENTS)
                    .setStyle(NotificationCompat.BigTextStyle().bigText(text))
                    .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    builder.setShortcutId(type)
                }
            }
            if (pending != null) builder.setContentIntent(pending)
            return builder.build()
        }
    }
}
