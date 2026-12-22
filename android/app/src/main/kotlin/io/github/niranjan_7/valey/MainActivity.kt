package io.github.niranjan_7.valey

import android.content.pm.ApplicationInfo
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

// FlutterFragmentActivity (not FlutterActivity): BiometricPrompt, used by
// local_auth and biometric_storage, needs a FragmentActivity host. With a plain
// FlutterActivity every fingerprint request fails immediately.
class MainActivity : FlutterFragmentActivity() {
    private var securePdf: SecurePdf? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Block screenshots and screen recording in release builds. Debug builds
        // allow them so emulators and screen mirroring work during development.
        val isDebuggable = (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
        if (!isDebuggable) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        SecureClipboard(applicationContext, messenger)
        DeviceClock(applicationContext, messenger)
        Dialer(applicationContext, messenger)
        securePdf = SecurePdf(applicationContext, messenger)
    }

    override fun onDestroy() {
        securePdf?.closeAll()
        super.onDestroy()
    }
}
