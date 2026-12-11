package io.github.qiuwenzheng.robobean.system

import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.AlarmClock
import android.provider.CalendarContract
import android.provider.Settings

/** 不经过界面、直接用 Intent 完成的系统能力（设计文档 5.6，执行通道的第 1 层）。 */
object SystemActions {
    private val SETTINGS_PAGES = mapOf(
        "main" to Settings.ACTION_SETTINGS,
        "display" to Settings.ACTION_DISPLAY_SETTINGS,
        "wifi" to Settings.ACTION_WIFI_SETTINGS,
        "bluetooth" to Settings.ACTION_BLUETOOTH_SETTINGS,
        "sound" to Settings.ACTION_SOUND_SETTINGS,
        "battery" to Settings.ACTION_BATTERY_SAVER_SETTINGS,
        "apps" to Settings.ACTION_APPLICATION_SETTINGS,
        "accessibility" to Settings.ACTION_ACCESSIBILITY_SETTINGS,
        "date" to Settings.ACTION_DATE_SETTINGS,
        "location" to Settings.ACTION_LOCATION_SOURCE_SETTINGS,
        "nfc" to Settings.ACTION_NFC_SETTINGS,
    )

    /** EXTRA_SKIP_UI 请求时钟直接保存、不弹编辑界面；有的时钟 App 会忽略它，这时界面上还要确认。 */
    fun setAlarm(context: Context, hour: Int, minute: Int, label: String?): Boolean {
        val intent = Intent(AlarmClock.ACTION_SET_ALARM)
            .putExtra(AlarmClock.EXTRA_HOUR, hour)
            .putExtra(AlarmClock.EXTRA_MINUTES, minute)
            .putExtra(AlarmClock.EXTRA_SKIP_UI, true)
        if (label != null) intent.putExtra(AlarmClock.EXTRA_MESSAGE, label)
        return start(context, intent)
    }

    fun openSettings(context: Context, page: String): Boolean {
        val action = SETTINGS_PAGES[page] ?: return false
        return start(context, Intent(action))
    }

    fun insertCalendarEvent(
        context: Context,
        title: String,
        beginMillis: Long,
        endMillis: Long,
        location: String?,
        description: String?,
    ): Boolean {
        val intent = Intent(Intent.ACTION_INSERT, CalendarContract.Events.CONTENT_URI)
            .putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, beginMillis)
            .putExtra(CalendarContract.EXTRA_EVENT_END_TIME, endMillis)
            .putExtra(CalendarContract.Events.TITLE, title)
        if (location != null) intent.putExtra(CalendarContract.Events.EVENT_LOCATION, location)
        if (description != null) intent.putExtra(CalendarContract.Events.DESCRIPTION, description)
        return start(context, intent)
    }

    fun composeSms(context: Context, number: String, text: String): Boolean =
        start(context, Intent(Intent.ACTION_SENDTO, Uri.fromParts("smsto", number, null)).putExtra("sms_body", text))

    /**
     * 没有应用能处理时返回 false。有多个、用户又没设默认的，系统会弹出选择框，选完会被 MagicOS
     * 当成后台启动拦下，所以直接用系统自带的那个。
     */
    private fun start(context: Context, intent: Intent): Boolean {
        val pm = context.packageManager
        @Suppress("DEPRECATION")
        val apps = pm.queryIntentActivities(intent, PackageManager.MATCH_DEFAULT_ONLY)
            .map { it.activityInfo.applicationInfo }
        if (apps.isEmpty()) return false
        val default = intent.resolveActivity(pm)?.packageName
        if (apps.none { it.packageName == default }) {
            intent.setPackage(apps.find { it.flags and ApplicationInfo.FLAG_SYSTEM != 0 }?.packageName)
        }
        LaunchActivity.start(context, intent)
        return true
    }
}
