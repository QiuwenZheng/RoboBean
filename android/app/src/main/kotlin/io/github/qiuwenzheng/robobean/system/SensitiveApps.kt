package io.github.qiuwenzheng.robobean.system

import android.content.Context
import android.content.pm.PackageManager

/**
 * 支付、银行、证券、密码类应用：不读屏、不截图、不操作（设计文档 9.4）。
 * 按应用名里的关键词判断：国内的银行和支付应用太多，列包名列不全。
 */
object SensitiveApps {
    private val KEYWORDS = Regex(
        "银行|钱包|支付|闪付|人民币|证券|基金|股票|金融|财富|同花顺|密码|验证器|" +
            "bank|wallet|\\bpay|alipay|authenticator|1password|bitwarden",
        RegexOption.IGNORE_CASE,
    )

    /** 包名对应的应用名，不是这类应用时存空字符串。 */
    private val names = HashMap<String, String>()

    /** [packageName] 是这类应用时返回它的名字，否则返回 null。 */
    @Synchronized
    fun nameOf(context: Context, packageName: String): String? = names.getOrPut(packageName) {
        val pm = context.packageManager
        val name = try {
            pm.getApplicationInfo(packageName, 0).loadLabel(pm).toString()
        } catch (e: PackageManager.NameNotFoundException) {
            packageName // 没有桌面图标的应用查不到名字，按包名判断。
        }
        if (KEYWORDS.containsMatchIn(name)) name else ""
    }.ifEmpty { null }
}
