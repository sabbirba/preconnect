package com.sabbirba.preconnect

import android.app.Activity
import android.content.Intent
import android.os.Bundle

class PushLinkActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!PushChannel.openLink(this, intent)) {
            startActivity(
                Intent(intent)
                    .setClass(this, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
        }
        finish()
    }
}
