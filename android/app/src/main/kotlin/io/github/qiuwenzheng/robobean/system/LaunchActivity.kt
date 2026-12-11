package io.github.qiuwenzheng.robobean.system

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent

/**
 * 透明的中转页。MagicOS 不让后台应用启动没在运行的应用（设计文档第 12 节），
 * 所以先把这一页调到前台，再从这里启动。
 */
class LaunchActivity : Activity() {
    companion object {
        private const val TARGET = "target"

        /** 传入已连接的无障碍服务作为 [context]：绑定了无障碍服务的 App 允许从后台启动自己的 Activity。 */
        fun start(context: Context, target: Intent) = context.startActivity(
            Intent(context, LaunchActivity::class.java)
                .putExtra(TARGET, target.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION),
        )
    }

    override fun onResume() {
        super.onResume()
        @Suppress("DEPRECATION")
        val target = intent.getParcelableExtra<Intent>(TARGET)
        // 绝不抛出：原生层崩溃会让系统关掉无障碍服务。
        try {
            startActivity(target)
        } catch (e: ActivityNotFoundException) {
        } catch (e: SecurityException) {
        }
        finish()
    }
}
