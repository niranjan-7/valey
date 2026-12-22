package io.github.niranjan_7.valey

import android.content.Context
import android.os.SystemClock
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Gives the failed-passcode cooldown a clock the user can't change.
 *
 * - `elapsed`: milliseconds since the phone booted ([SystemClock.elapsedRealtime]).
 *   Changing the date or time doesn't affect it, and it keeps counting while the
 *   screen is off.
 * - `boot`: how many times the phone has restarted, so a restart (when `elapsed`
 *   starts again from zero) can be told apart from the same session. -1 if the
 *   system won't say.
 */
class DeviceClock(private val context: Context, messenger: BinaryMessenger) {
    companion object {
        const val CHANNEL = "io.github.niranjan_7.valey/clock"
    }

    init {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "snapshot" -> result.success(
                    mapOf(
                        "elapsed" to SystemClock.elapsedRealtime(),
                        "boot" to bootCount()
                    )
                )
                else -> result.notImplemented()
            }
        }
    }

    private fun bootCount(): Int = try {
        Settings.Global.getInt(context.contentResolver, Settings.Global.BOOT_COUNT, -1)
    } catch (_: Throwable) {
        -1
    }
}
