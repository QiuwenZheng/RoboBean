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

class MainActivity : FlutterActivity() {
    override fun provideFlutterEngine(context: Context): FlutterEngine = AutomationBridge.obtainEngine(context)

    // 这个 Activity 销毁后，引擎仍继续运行 Dart（以及正在执行的任务）。
    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        captureDebugScript(intent)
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
