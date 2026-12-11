package io.github.qiuwenzheng.robobean

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.github.qiuwenzheng.robobean.bridge.AutomationBridge
import io.github.qiuwenzheng.robobean.system.AccessibilityRestorer

class MainActivity : FlutterActivity() {
    companion object {
        /** 带上它启动时，向用户要通讯录权限。 */
        const val REQUEST_CONTACTS = "request_contacts"
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine = AutomationBridge.obtainEngine(context)

    // 这个 Activity 销毁后，引擎仍继续运行 Dart（以及正在执行的任务）。
    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun onCreate(savedInstanceState: Bundle?) {
        // 放在最前面：在 Dart 第一次读取服务状态之前，先把被系统清理掉的无障碍服务恢复回来。
        AccessibilityRestorer.restoreIfNeeded(this)
        super.onCreate(savedInstanceState)
        // 系统重建 Activity（从最近任务打开、进程被回收后恢复）时，拿到的还是当初的启动 intent，
        // 里面的脚本早就执行过了，不能再跑一遍。
        val relaunched = savedInstanceState != null ||
            (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0
        // 引擎可能比 Activity 活得久（Activity 退出后引擎还在），这时 Dart 不会自己来取脚本，要通知它。
        if (!relaunched && captureDebugScript(intent)) AutomationBridge.notifyDebugScriptReady()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 0)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.hasExtra(REQUEST_CONTACTS)) requestPermissions(arrayOf(Manifest.permission.READ_CONTACTS), 0)
        // 已在运行的 Dart 侧自己察觉不到新 intent：Activity 可能一直处于 resumed 状态，不会触发 onResume。
        if (captureDebugScript(intent)) AutomationBridge.notifyDebugScriptReady()
    }

    /**
     * 处理 `adb shell am start --activity-single-top -n <pkg>/.DebugScriptEntry --es script "open ...;observe"`。
     * 只认经过 DebugScriptEntry 来的 intent：这个入口只在 debug 包里有，而且要求只有 adb 才有的权限。
     * 返回是否保存了脚本。
     */
    private fun captureDebugScript(intent: Intent?): Boolean {
        val script = intent?.getStringExtra("script") ?: return false
        intent.removeExtra("script")
        if (intent.component?.className != "$packageName.DebugScriptEntry") return false
        AutomationBridge.pendingDebugScript = script
        return true
    }
}
