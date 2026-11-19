package io.github.qiuwenzheng.andrent

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.github.qiuwenzheng.andrent.bridge.AutomationBridge
import io.github.qiuwenzheng.andrent.system.AccessibilityRestorer

class MainActivity : FlutterActivity() {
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
        // 已在运行的 Dart 侧自己察觉不到新 intent：Activity 可能一直处于 resumed 状态，不会触发 onResume。
        if (captureDebugScript(intent)) AutomationBridge.notifyDebugScriptReady()
    }

    /**
     * 处理 debug 包收到的 `adb shell am start --activity-single-top -n <pkg>/.MainActivity --es script "open ...;observe"`。
     * 返回是否保存了脚本。
     */
    private fun captureDebugScript(intent: Intent?): Boolean {
        val debuggable = (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
        val script = intent?.getStringExtra("script") ?: return false
        intent.removeExtra("script")
        if (!debuggable) return false
        AutomationBridge.pendingDebugScript = script
        return true
    }
}
