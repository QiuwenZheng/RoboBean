package io.github.qiuwenzheng.robobean.system

import android.content.Context
import android.net.Uri
import android.provider.ContactsContract.CommonDataKinds.Phone

object Contacts {
    /** 名字里包含 [name] 的联系人，每项是"姓名 号码"，最多 20 个。调用前先确认有通讯录权限。 */
    fun search(context: Context, name: String): List<String> {
        val uri = Uri.withAppendedPath(Phone.CONTENT_FILTER_URI, Uri.encode(name))
        val found = LinkedHashSet<String>()
        context.contentResolver.query(uri, arrayOf(Phone.DISPLAY_NAME, Phone.NUMBER), null, null, null)?.use {
            while (found.size < 20 && it.moveToNext()) found += "${it.getString(0)} ${it.getString(1)}"
        }
        return found.toList()
    }
}
