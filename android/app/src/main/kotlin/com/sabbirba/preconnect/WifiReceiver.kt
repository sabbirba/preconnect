package com.sabbirba.preconnect

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.wifi.WifiManager
import androidx.core.content.edit

class WifiReceiver : BroadcastReceiver() {
    override fun onReceive(
        context: Context,
        intent: Intent?,
    ) {
        if (intent?.action != WifiManager.ACTION_WIFI_NETWORK_SUGGESTION_POST_CONNECTION) {
            return
        }

        val started = WifiTileController.autoLogin(context)
        val prefs = context.getSharedPreferences("preconnect.network_assist", Context.MODE_PRIVATE)
        prefs.edit {
            putBoolean("wifi_post_connection_pending", !started)
            putLong("wifi_post_connection_at", System.currentTimeMillis())
        }
    }
}
