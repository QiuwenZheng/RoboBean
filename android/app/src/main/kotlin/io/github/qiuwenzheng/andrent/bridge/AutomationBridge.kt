package io.github.qiuwenzheng.andrent.bridge

import android.content.Context
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.launch

/**
 * Owns the app-wide Flutter engine and the channels to Dart. The engine outlives MainActivity,
 * so a running task keeps going while other apps are in front (design doc section 4).
 */
object AutomationBridge {
    private const val ENGINE_ID = "andrent"
    private val scope = MainScope()
    private var events: AutomationEventsApi? = null

    /** Set by MainActivity from an adb intent extra; read once by Dart. */
    @Volatile
    var pendingDebugScript: String? = null

    fun obtainEngine(context: Context): FlutterEngine {
        FlutterEngineCache.getInstance().get(ENGINE_ID)?.let { return it }

        val appContext = context.applicationContext
        val engine = FlutterEngine(appContext)
        val messenger = engine.dartExecutor.binaryMessenger
        AutomationHostApi.setUp(messenger, AutomationApiImpl(appContext))
        events = AutomationEventsApi(messenger)
        engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        FlutterEngineCache.getInstance().put(ENGINE_ID, engine)
        return engine
    }

    fun notifyServiceState(connected: Boolean) {
        val api = events ?: return
        scope.launch { runCatching { api.onServiceStateChanged(connected) } }
    }

    fun requestStop() {
        val api = events ?: return
        scope.launch { runCatching { api.onStopRequested() } }
    }

    fun notifyDebugScriptReady() {
        val api = events ?: return
        scope.launch { runCatching { api.onDebugScriptReady() } }
    }
}
