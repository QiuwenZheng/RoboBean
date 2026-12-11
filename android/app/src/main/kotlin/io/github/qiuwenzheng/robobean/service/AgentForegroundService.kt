package io.github.qiuwenzheng.robobean.service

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
import io.github.qiuwenzheng.robobean.MainActivity
import io.github.qiuwenzheng.robobean.R
import io.github.qiuwenzheng.robobean.bridge.AutomationBridge

/** 任务运行期间让进程保持前台状态，并在通知里提供停止按钮。 */
class AgentForegroundService : Service() {
    companion object {
        private const val CHANNEL_ID = "agent_run"
        private const val NOTIFICATION_ID = 1
        private const val ACTION_STOP_RUN = "io.github.qiuwenzheng.robobean.action.STOP_RUN"
        private const val ACTION_SHUTDOWN = "io.github.qiuwenzheng.robobean.action.SHUTDOWN"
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
         * 用 startService() 送一条停止命令，而不是直接 stopService()：命令排在还没处理完的启动请求之后，
         * 避免在 startForeground() 之前停止导致崩溃（在 MagicOS 上崩溃还会顺带关掉无障碍服务）。
         * 也不用 startForegroundService()：任务结束时 App 多半在后台，Android 12+ 会拒绝从后台启动前台服务；
         * 而任务期间 App 有前台服务在跑，算作前台，startService() 不受后台限制。
         */
        fun stop(context: Context) {
            if (!started) return
            started = false
            val intent = Intent(context, AgentForegroundService::class.java).setAction(ACTION_SHUTDOWN)
            try {
                context.startService(intent)
            } catch (e: IllegalStateException) {
                // 万一仍被当作后台启动拒绝：这时任务已经跑了一段时间，startForeground() 早就调用过，直接停止是安全的。
                context.stopService(intent)
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            // 来自通知栏按钮，经由 startService() 启动，没有必须调用 startForeground() 的要求。
            ACTION_STOP_RUN -> {
                AutomationBridge.requestStop()
                return START_NOT_STICKY
            }
            // 带上 startId：如果后面又有新的启动请求在排队（紧接着开始了下一次任务），服务就不会被停掉。
            ACTION_SHUTDOWN -> {
                if (stopSelfResult(startId)) stopForeground(STOP_FOREGROUND_REMOVE)
                return START_NOT_STICKY
            }
        }

        // 每次 startForegroundService() 调用都必须用 startForeground() 回应。
        val title = intent?.getStringExtra(EXTRA_TITLE) ?: getString(R.string.run_notification_title)
        val notification = buildNotification(title)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIFICATION_ID, notification)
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
