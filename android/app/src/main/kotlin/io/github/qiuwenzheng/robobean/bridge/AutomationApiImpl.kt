package io.github.qiuwenzheng.robobean.bridge

import android.Manifest
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.PowerManager
import android.provider.Settings
import androidx.core.content.FileProvider
import io.github.qiuwenzheng.robobean.MainActivity
import io.github.qiuwenzheng.robobean.automation.AgentAccessibilityService
import io.github.qiuwenzheng.robobean.service.AgentForegroundService
import io.github.qiuwenzheng.robobean.system.AccessibilityRestorer
import io.github.qiuwenzheng.robobean.system.AppLauncher
import io.github.qiuwenzheng.robobean.system.Contacts
import io.github.qiuwenzheng.robobean.system.SystemActions
import java.io.File
import java.util.concurrent.Executors
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.withContext

class AutomationApiImpl(private val context: Context) : AutomationHostApi {
    /** 单线程，保证观察和动作不会交错执行。 */
    private val worker = Executors.newSingleThreadExecutor().asCoroutineDispatcher()

    private fun service(): AgentAccessibilityService =
        AgentAccessibilityService.instance ?: throw FlutterError("service_disconnected", "无障碍服务未连接")

    override fun getStatus(): ServiceStatus = ServiceStatus(
        enabled = AccessibilityRestorer.isEnabled(context),
        connected = AgentAccessibilityService.instance != null,
        ignoringBatteryOptimizations = context.getSystemService(PowerManager::class.java)
            .isIgnoringBatteryOptimizations(context.packageName),
        notificationsAllowed = context.getSystemService(NotificationManager::class.java).areNotificationsEnabled(),
        contactsAllowed = contactsAllowed(),
        autoRestoreGranted = AccessibilityRestorer.isGranted(context),
        restoredThisLaunch = AccessibilityRestorer.restoredThisLaunch,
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

    override suspend fun screenshot(marks: Boolean): Screenshot {
        val service = service()
        return withContext(worker) { service.capturer.capture(marks) }
    }

    override fun listLaunchableApps(): List<AppInfo> = AppLauncher.list(context)

    override fun launchApp(packageName: String): Boolean = AppLauncher.launch(launchContext(), packageName)

    override fun startForegroundRun(title: String) = AgentForegroundService.start(context, title)

    override fun stopForegroundRun() = AgentForegroundService.stop(context)

    override fun showOverlay(text: String) = service().overlay.show(text)

    override fun hideOverlay() {
        AgentAccessibilityService.instance?.overlay?.hide()
    }

    override suspend fun prompt(text: String, question: Boolean): String? = service().overlay.prompt(text, question)

    override fun takePendingDebugScript(): String? =
        AutomationBridge.pendingDebugScript.also { AutomationBridge.pendingDebugScript = null }

    override fun setAlarm(hour: Long, minute: Long, label: String?): Boolean =
        SystemActions.setAlarm(launchContext(), hour.toInt(), minute.toInt(), label)

    override fun openSettings(page: String): Boolean = SystemActions.openSettings(launchContext(), page)

    override fun insertCalendarEvent(
        title: String,
        beginMillis: Long,
        endMillis: Long,
        location: String?,
        description: String?,
    ): Boolean = SystemActions.insertCalendarEvent(launchContext(), title, beginMillis, endMillis, location, description)

    override fun composeSms(number: String, text: String): Boolean =
        SystemActions.composeSms(launchContext(), number, text)

    override fun searchContacts(name: String): List<String>? =
        if (contactsAllowed()) Contacts.search(context, name) else null

    /** 权限只能由 Activity 来要。 */
    override fun requestContactsPermission() = startSettings(
        Intent(context, MainActivity::class.java).putExtra(MainActivity.REQUEST_CONTACTS, true),
    )

    override fun appVersion(): String = context.packageManager.getPackageInfo(context.packageName, 0).versionName!!

    /** 其他应用读不到本 App 的文件，所以用 FileProvider 生成一个只给安装器临时读取的地址。 */
    override fun installApk(path: String) = startSettings(
        Intent(Intent.ACTION_VIEW)
            .setDataAndType(
                FileProvider.getUriForFile(context, "${context.packageName}.update", File(path)),
                "application/vnd.android.package-archive",
            )
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION),
    )

    private fun contactsAllowed() =
        context.checkSelfPermission(Manifest.permission.READ_CONTACTS) == PackageManager.PERMISSION_GRANTED

    /** 无障碍服务连着时用它启动 Activity，这样 App 在后台也能打开别的页面。 */
    private fun launchContext(): Context = AgentAccessibilityService.instance ?: context

    private fun packageUri(): Uri = Uri.fromParts("package", context.packageName, null)

    private fun startSettings(intent: Intent) {
        context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }
}
