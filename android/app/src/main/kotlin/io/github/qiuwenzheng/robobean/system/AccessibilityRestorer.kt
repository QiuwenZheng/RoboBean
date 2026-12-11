package io.github.qiuwenzheng.robobean.system

import android.Manifest
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.provider.Settings
import io.github.qiuwenzheng.robobean.automation.AgentAccessibilityService

/**
 * 可选的无障碍自动恢复（设计文档第 12 节）。
 *
 * MagicOS 清理后台时会强行停止 App，系统随之把它的无障碍服务移出已开启列表。用户用 adb 给 App
 * 授予 WRITE_SECURE_SETTINGS 之后，App 每次打开时可以把服务重新写回去。
 *
 * 只恢复"被强行停止或崩溃带关"的情况。用户自己在设置里关掉服务时，服务会正常收到 onUnbind，
 * 这时记下"不想要"，之后就不再自动打开；被强行停止或崩溃时进程直接被杀，收不到任何回调，
 * 记录保持"想要"。
 */
object AccessibilityRestorer {
    private const val PREFS = "accessibility_restorer"
    private const val KEY_WANTED = "wanted"

    /** 这次进程启动时是否做过恢复，供调试页显示。 */
    @Volatile
    var restoredThisLaunch = false
        private set

    fun isGranted(context: Context): Boolean =
        context.checkSelfPermission(Manifest.permission.WRITE_SECURE_SETTINGS) == PackageManager.PERMISSION_GRANTED

    /** 服务在系统设置的已开启列表里。 */
    fun isEnabled(context: Context): Boolean {
        val component = ComponentName(context, AgentAccessibilityService::class.java)
        return enabledServices(context).any { ComponentName.unflattenFromString(it) == component }
    }

    /**
     * 记下用户是否想让服务开着。在主线程的服务回调里调用，用 commit 同步写盘：
     * 进程随时可能被强行停止，异步写入可能来不及落盘。
     */
    fun setWanted(context: Context, wanted: Boolean) {
        prefs(context).edit().putBoolean(KEY_WANTED, wanted).commit()
    }

    /** 已授权、用户想要、服务却不在已开启列表里时，把它加回去。返回是否做了恢复。 */
    fun restoreIfNeeded(context: Context): Boolean {
        if (!isGranted(context) || !prefs(context).getBoolean(KEY_WANTED, false) || isEnabled(context)) {
            return false
        }
        val component = ComponentName(context, AgentAccessibilityService::class.java).flattenToString()
        val resolver = context.contentResolver
        return try {
            Settings.Secure.putString(
                resolver,
                Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES,
                (enabledServices(context) + component).joinToString(":"),
            )
            Settings.Secure.putInt(resolver, Settings.Secure.ACCESSIBILITY_ENABLED, 1)
            restoredThisLaunch = true
            true
        } catch (e: SecurityException) {
            // 检查之后权限可能被收回（pm revoke），这里不能崩：崩溃本身就会再关掉一次服务。
            false
        }
    }

    private fun enabledServices(context: Context): List<String> =
        Settings.Secure.getString(context.contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES)
            ?.split(':')
            ?.filter { it.isNotBlank() }
            .orEmpty()

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
}
