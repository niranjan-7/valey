package io.github.niranjan_7.valey

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.os.PersistableBundle
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Copies secrets to the clipboard flagged as sensitive, and clears them again.
 *
 * Flutter's own clipboard API can't set the sensitive flag. Android 13+ then
 * shows the copied text in the copy-preview popup and keyboards may store it
 * in their clipboard history.
 */
class SecureClipboard(private val context: Context, messenger: BinaryMessenger) {
    companion object {
        const val CHANNEL = "io.github.niranjan_7.valey/clipboard"
        private const val TAG = "ValeyClip"

        // ClipDescription.EXTRA_IS_SENSITIVE (API 33). Older versions ignore the key.
        // Android answers by hiding the copy preview (it swaps in its own
        // SUPPRESS_CLIPBOARD_OVERLAY marker and drops any other extras we add).
        private const val EXTRA_IS_SENSITIVE = "android.content.extra.IS_SENSITIVE"
    }

    // The system stamps each clip with the time it was set. Remembering ours is how we
    // recognise it later: Android strips custom tags from a clip's extras, and blocks
    // apps from reading clip text in the background.
    private var ourClipTimestamp = 0L

    private val clipboard: ClipboardManager
        get() = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager

    init {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "copySensitive" -> {
                    val text = call.argument<String>("text")
                    if (text == null) {
                        result.error("ARG", "text is required", null)
                    } else {
                        copySensitive(text)
                        result.success(null)
                    }
                }
                "clearIfMine" -> result.success(clearIfMine())
                else -> result.notImplemented()
            }
        }
    }

    private fun copySensitive(text: String) {
        val clip = ClipData.newPlainText("Valey", text)
        clip.description.extras = PersistableBundle().apply {
            putBoolean(EXTRA_IS_SENSITIVE, true)
        }
        clipboard.setPrimaryClip(clip)
        ourClipTimestamp = clipboard.primaryClipDescription?.timestamp ?: 0L
    }

    /**
     * Clears the clipboard only if it still holds Valey's own clip, recognised by the
     * exact time the system stamped it. Reading the clip's description (not its text)
     * is allowed even while the app is in the background, which is where the wipe
     * timer usually fires. A clip copied from anywhere else has a different stamp, so
     * it's never touched.
     */
    private fun clearIfMine(): Boolean {
        val desc = clipboard.primaryClipDescription
        val mine = ourClipTimestamp != 0L && desc?.timestamp == ourClipTimestamp
        if (mine) {
            clipboard.clearPrimaryClip()
            ourClipTimestamp = 0L
        }
        return mine
    }
}
