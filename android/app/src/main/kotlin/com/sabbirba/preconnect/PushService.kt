package com.sabbirba.preconnect

import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

class PushService : FirebaseMessagingService() {
    override fun onRegistered(installationId: String) {
        PushChannel.registered(installationId)
    }

    override fun onMessageReceived(message: RemoteMessage) {
        val data = HashMap<String, Any?>(message.data)
        message.notification?.let {
            data.putIfAbsent("title", it.title)
            data.putIfAbsent("body", it.body)
        }
        PushChannel.deliver(data)
    }
}
