package ai.kodif.chat

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.browser.customtabs.CustomTabsIntent

/** Opens what leaves the chat: links, and the app's settings. */
internal object Links {
    /** A Custom Tab for http/https, the system for mailto, tel and the like; nothing for other schemes. */
    fun open(context: Context, uri: Uri) {
        when (uri.scheme?.lowercase()) {
            "http", "https" -> {
                val tab = CustomTabsIntent.Builder().setShowTitle(true).build().intent.setData(uri)
                if (!start(context, tab)) start(context, Intent(Intent.ACTION_VIEW, uri))
            }
            "mailto", "tel", "sms", "smsto", "geo" -> start(context, Intent(Intent.ACTION_VIEW, uri))
        }
    }

    /** Starts [intent] from [context] (a new task when it isn't an activity); false when nothing can handle it. */
    fun start(context: Context, intent: Intent): Boolean {
        if (context !is Activity) intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        return try {
            context.startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }
}
