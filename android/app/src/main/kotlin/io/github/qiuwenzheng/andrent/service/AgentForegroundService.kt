package io.github.qiuwenzheng.andrent.service

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.os.Build
import android.os.IBinder
import io.github.qiuwenzheng.andrent.MainActivity
import io.github.qiuwenzheng.andrent.R
import io.github.qiuwenzheng.andrent.bridge.AutomationBridge

/** Keeps the process in the foreground while a task runs, with a stop action in the notification. */
class AgentForegroundService : Service() {
    companion object {
        private const val CHANNEL_ID = "agent_run"
        private const val NOTIFICATION_ID = 1
        private const val ACTION_STOP_RUN = "io.github.qiuwenzheng.andrent.action.STOP_RUN"
        private const val ACTION_SHUTDOWN = "io.github.qiuwenzheng.andrent.action.SHUTDOWN"
        private const val EXTRA_TITLE = "title"

        @Volatile
        private var started = false

        fun start(context: Context, title: String) {
            started = true
            context.startForegroundService(
                Intent(context, AgentForegroundService::class.java).putExtra(EXTRA_TITLE, title),
            )
        }

        /**
         * Stops through onStartCommand rather than stopService(), so it is handled after a start that
         * is still pending: stopping before startForeground() crashes the app, and on MagicOS a crash
         * also switches the accessibility service off.
         */
        fun stop(context: Context) {
            if (!started) return
            started = false
            context.startForegroundService(
                Intent(context, AgentForegroundService::class.java).setAction(ACTION_SHUTDOWN),
            )
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // From the notification button, via startService(): no foreground obligation.
        if (intent?.action == ACTION_STOP_RUN) {
            AutomationBridge.requestStop()
            return START_NOT_STICKY
        }

        // Every startForegroundService() call must be answered with startForeground(), shutdown included.
        val title = intent?.getStringExtra(EXTRA_TITLE) ?: getString(R.string.run_notification_title)
        val notification = buildNotification(title)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }

        if (intent?.action == ACTION_SHUTDOWN) {
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
        }
        return START_NOT_STICKY
    }

    private fun buildNotification(title: String): Notification {
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, getString(R.string.run_channel_name), NotificationManager.IMPORTANCE_LOW),
        )

        val openApp = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val stop = PendingIntent.getService(
            this,
            1,
            Intent(this, AgentForegroundService::class.java).setAction(ACTION_STOP_RUN),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val stopAction = Notification.Action.Builder(
            Icon.createWithResource(this, android.R.drawable.ic_media_pause),
            getString(R.string.stop),
            stop,
        ).build()

        return Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle(title)
            .setOngoing(true)
            .setContentIntent(openApp)
            .addAction(stopAction)
            .build()
    }
}
