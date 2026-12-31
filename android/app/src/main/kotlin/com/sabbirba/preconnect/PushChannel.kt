package com.sabbirba.preconnect

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import com.google.firebase.messaging.FirebaseMessaging
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

class PushChannel(messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "preconnect/push")
    private var listening = false

    fun configure() {
        active = this
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "token" -> {
                    waiting.add(result)
                    FirebaseMessaging.getInstance().register().addOnFailureListener {
                        registered(null)
                    }
                }

                "launchMessage" -> {
                    listening = true
                    result.success(launchMessage)
                    launchMessage = null
                }

                else -> result.notImplemented()
            }
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        if (active === this) active = null
    }

    companion object {
        private val main = Handler(Looper.getMainLooper())

        @Volatile private var active: PushChannel? = null
        private var launchMessage: Map<String, Any?>? = null
        private val waiting = mutableListOf<MethodChannel.Result>()

        fun registered(installationId: String?) {
            main.post {
                val results = waiting.toList()
                waiting.clear()
                results.forEach { it.success(installationId) }
            }
        }

        fun deliver(data: Map<String, Any?>) {
            main.post { active?.let { it.channel.invokeMethod("onMessage", data) } }
        }

        private fun link(data: Map<String, String?>): Uri? {
            val action = data["payload"] ?: data["action"]
            if (
                data["type"] == "chat_message" ||
                    action == "captive_wifi" ||
                    action == "notifications"
            )
                return null
            val url = data["url"]?.trim()?.let(Uri::parse) ?: return null
            val scheme = url.scheme?.lowercase()
            return if ((scheme == "http" || scheme == "https") && !url.host.isNullOrEmpty()) url
            else null
        }

        private fun payload(intent: Intent?): Map<String, String?>? {
            val extras = intent?.extras ?: return null
            if (extras.getString("google.message_id") == null) return null
            return extras
                .keySet()
                .filterNot {
                    it.startsWith("google.") ||
                        it.startsWith("gcm.") ||
                        it == "from" ||
                        it == "collapse_key"
                }
                .associateWith { extras.getString(it) }
        }

        private fun browse(activity: Activity, url: Uri): Boolean =
            try {
                activity.startActivity(
                    Intent(Intent.ACTION_VIEW, url)
                        .addCategory(Intent.CATEGORY_BROWSABLE)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                )
                true
            } catch (_: Exception) {
                false
            }

        fun openLink(activity: Activity, intent: Intent?): Boolean =
            payload(intent)?.let(::link)?.let { browse(activity, it) } == true

        fun opened(activity: Activity, intent: Intent?) {
            val data = payload(intent) ?: return
            intent?.removeExtra("google.message_id")
            if (link(data)?.let { browse(activity, it) } == true) return
            val channel = active
            if (channel != null && channel.listening) {
                channel.channel.invokeMethod("onOpened", data)
            } else {
                launchMessage = data
            }
        }
    }
}
