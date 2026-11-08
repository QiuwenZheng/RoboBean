package io.github.qiuwenzheng.andrent.bridge

import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.PowerManager
import android.provider.Settings
import io.github.qiuwenzheng.andrent.automation.AgentAccessibilityService
import io.github.qiuwenzheng.andrent.service.AgentForegroundService
import io.github.qiuwenzheng.andrent.system.AppLauncher
import java.util.concurrent.Executors
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.withContext

class AutomationApiImpl(private val context: Context) : AutomationHostApi {
    /** One thread, so observations and actions never interleave. */
    private val worker = Executors.newSingleThreadExecutor().asCoroutineDispatcher()

    private fun service(): AgentAccessibilityService =
        AgentAccessibilityService.instance ?: throw FlutterError("service_disconnected", "无障碍服务未连接")

    override fun getStatus(): ServiceStatus = ServiceStatus(
        enabled = isServiceEnabled(),
        connected = AgentAccessibilityService.instance != null,
        ignoringBatteryOptimizations = context.getSystemService(PowerManager::class.java)
            .isIgnoringBatteryOptimizations(context.packageName),
        notificationsAllowed = context.getSystemService(NotificationManager::class.java).areNotificationsEnabled(),
    )

    override fun openAccessibilitySettings() = startSettings(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))

    override fun openAppDetailsSettings() =
        startSettings(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, packageUri()))

    override fun requestIgnoreBatteryOptimizations() =
        startSettings(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, packageUri()))

    override suspend fun observe(): Observation {
        val service = service()
        return withContext(worker) { service.collector.collect() }
    }

    override suspend fun perform(request: ActionRequest): ActionResult {
        val service = service()
        return withContext(worker) { service.executor.perform(request) }
    }

    override suspend fun waitForIdle(quietMs: Long, timeoutMs: Long): Boolean =
        service().waitForIdle(quietMs, timeoutMs)

    override fun listLaunchableApps(): List<AppInfo> = AppLauncher.list(context)

    override fun launchApp(packageName: String): Boolean =
        AppLauncher.launch(AgentAccessibilityService.instance ?: context, packageName)

    override fun startForegroundRun(title: String) = AgentForegroundService.start(context, title)

    override fun stopForegroundRun() = AgentForegroundService.stop(context)

    override fun showOverlay(text: String) = service().overlay.show(text)

    override fun hideOverlay() {
        AgentAccessibilityService.instance?.overlay?.hide()
    }

    override fun takePendingDebugScript(): String? =
        AutomationBridge.pendingDebugScript.also { AutomationBridge.pendingDebugScript = null }

    private fun isServiceEnabled(): Boolean {
        val enabled = Settings.Secure.getString(
            context.contentResolver,
            Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES,
        ) ?: return false
        val component = ComponentName(context, AgentAccessibilityService::class.java)
        return enabled.split(':').any { ComponentName.unflattenFromString(it) == component }
    }

    private fun packageUri(): Uri = Uri.fromParts("package", context.packageName, null)

    private fun startSettings(intent: Intent) {
        context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }
}
