package com.sabbirba.preconnect

import android.graphics.BitmapFactory
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.label.ImageLabeling
import com.google.mlkit.vision.label.defaults.ImageLabelerOptions
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

internal class ItemScanChannel {
    fun configure(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            val bytes = call.argument<ByteArray>("bytes")
            if (call.method != "scan" || bytes == null) {
                result.notImplemented()
                return@setMethodCallHandler
            }
            scan(bytes, result)
        }
    }

    private fun scan(
        bytes: ByteArray,
        result: MethodChannel.Result,
    ) {
        val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
        if (bitmap == null) {
            result.success(empty())
            return
        }
        val image = InputImage.fromBitmap(bitmap, 0)
        val labeler = ImageLabeling.getClient(ImageLabelerOptions.DEFAULT_OPTIONS)
        val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        val labels = labeler.process(image)
        val text = recognizer.process(image)
        Tasks.whenAllComplete(labels, text).addOnCompleteListener {
            val found =
                if (labels.isSuccessful) {
                    labels.result.filter { it.confidence >= MIN_CONFIDENCE }.take(MAX_LABELS).map { it.text }
                } else {
                    emptyList()
                }
            val lines = if (text.isSuccessful) text.result.text else ""
            labeler.close()
            recognizer.close()
            result.success(mapOf("labels" to found, "text" to lines))
        }
    }

    private fun empty(): Map<String, Any> = mapOf("labels" to emptyList<String>(), "text" to "")

    private companion object {
        const val CHANNEL = "preconnect/item_scan"
        const val MIN_CONFIDENCE = 0.5f
        const val MAX_LABELS = 12
    }
}
