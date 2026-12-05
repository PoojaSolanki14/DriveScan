package com.drivescan.app

import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        // Scans are IDs, bank statements and contracts. FLAG_SECURE blocks
        // screenshots and screen recording, and blanks the app's thumbnail in
        // Recents so a document is never visible in the task switcher. Set
        // before super.onCreate so the very first frame is already covered.
        window.setFlags(
            WindowManager.LayoutParams.FLAG_SECURE,
            WindowManager.LayoutParams.FLAG_SECURE,
        )
        super.onCreate(savedInstanceState)
    }
}
