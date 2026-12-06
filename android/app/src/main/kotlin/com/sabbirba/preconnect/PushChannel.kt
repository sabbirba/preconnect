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
                    FirebaseMessaging.getInstance().register().addOnFailureListener { registered(null) }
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

        @Volatile
        private var active: PushChannel? = null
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
            if (data["type"] == "chat_message" || action == "captive_wifi" || action == "notifications") return null
            val url = data["url"]?.trim()?.let(Uri::parse) ?: return null
            val scheme = url.scheme?.lowercase()
            return if ((scheme == "http" || scheme == "https") && !url.host.isNullOrEmpty()) url else null
        }

        fun opened(activity: Activity, intent: Intent?) {
            val extras = intent?.extras ?: return
            if (extras.getString("google.message_id") == null) return
            val data =
                extras
                    .keySet()
                    .filterNot { it.startsWith("google.") || it.startsWith("gcm.") || it == "from" || it == "collapse_key" }
                    .associateWith { extras.getString(it) }
            intent.removeExtra("google.message_id")
            link(data)?.let { url ->
                try {
                    activity.startActivity(Intent(Intent.ACTION_VIEW, url).addCategory(Intent.CATEGORY_BROWSABLE))
                    return
                } catch (_: Exception) {
                }
            }
            val channel = active
            if (channel != null && channel.listening) {
                channel.channel.invokeMethod("onOpened", data)
            } else {
                launchMessage = data
            }
        }
    }
}
