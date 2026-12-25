package com.example.iot_controller

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.speech.RecognizerIntent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val dictationRequest = 4101
    private var dictationResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "iothome/assistant")
            .setMethodCallHandler { call, result ->
                if (call.method != "dictate") {
                    result.notImplemented()
                } else if (dictationResult != null) {
                    result.error("speech_busy", null, null)
                } else {
                    val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                        .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                        .putExtra(RecognizerIntent.EXTRA_LANGUAGE, "vi-VN")
                    dictationResult = result
                    try {
                        startActivityForResult(intent, dictationRequest)
                    } catch (_: ActivityNotFoundException) {
                        dictationResult = null
                        result.error("speech_unavailable", null, null)
                    }
                }
            }
    }

    @Deprecated("Receives the result from the system speech recognition activity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != dictationRequest) return
        val result = dictationResult ?: return
        dictationResult = null
        result.success(
            if (resultCode == Activity.RESULT_OK) {
                data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()
            } else null
        )
    }
}
