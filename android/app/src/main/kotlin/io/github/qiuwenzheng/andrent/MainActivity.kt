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

    // The engine keeps running Dart (and any task) after this activity is gone.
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
        // A running Dart side does not see a new intent on its own: the activity may stay resumed.
        if (captureDebugScript(intent)) AutomationBridge.notifyDebugScriptReady()
    }

    /**
     * `adb shell am start --activity-single-top -n <pkg>/.MainActivity --es script "open ...;observe"`
     * in debuggable builds. Returns whether a script was stored.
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
