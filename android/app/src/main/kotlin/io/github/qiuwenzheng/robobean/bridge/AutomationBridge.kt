package io.github.qiuwenzheng.robobean.bridge

import android.content.Context
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.launch

/**
 * 持有全局唯一的 Flutter 引擎和通往 Dart 的通道。引擎的生命周期比 MainActivity 长，
 * 所以其他 App 在前台时，正在运行的任务也能继续（设计文档第 4 节）。
 */
object AutomationBridge {
    private const val ENGINE_ID = "robobean"
    private val scope = MainScope()
    private var events: AutomationEventsApi? = null

    /** 由 MainActivity 从 adb 传来的 intent extra 中设置，Dart 读取一次后清空。 */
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
