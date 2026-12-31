package com.sabbirba.preconnect

import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.security.GeneralSecurityException
import javax.crypto.Cipher
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec

internal object CipherChannel {
    fun configure(messenger: BinaryMessenger) {
        MethodChannel(messenger, "preconnect/cipher").setMethodCallHandler { call, result ->
            try {
                val mode =
                    if (call.method == "encrypt") Cipher.ENCRYPT_MODE else Cipher.DECRYPT_MODE
                val cipher = Cipher.getInstance("AES/CBC/PKCS5Padding")
                cipher.init(
                    mode,
                    SecretKeySpec(call.argument<ByteArray>("key"), "AES"),
                    IvParameterSpec(call.argument<ByteArray>("iv")),
                )
                result.success(cipher.doFinal(call.argument<ByteArray>("data")))
            } catch (error: GeneralSecurityException) {
                result.error("CIPHER", error.message, null)
            }
        }
    }
}
