package io.github.niranjan_7.valey

import android.content.Context
import android.content.Intent
import android.net.Uri
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Opens the dialer (ACTION_DIAL) with a number; the user still presses call. */
class Dialer(private val context: Context, messenger: BinaryMessenger) {
    init {
        MethodChannel(messenger, "io.github.niranjan_7.valey/dialer").setMethodCallHandler { call, result ->
            if (call.method != "dial") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val number = call.argument<String>("number")?.filter { it.isDigit() || it == '+' || it == '*' || it == '#' }
            if (number.isNullOrEmpty()) {
                result.success(false)
                return@setMethodCallHandler
            }
            try {
                val intent = Intent(Intent.ACTION_DIAL, Uri.parse("tel:" + Uri.encode(number)))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                context.startActivity(intent)
                result.success(true)
            } catch (e: Exception) {
                result.success(false)
            }
        }
    }
}
