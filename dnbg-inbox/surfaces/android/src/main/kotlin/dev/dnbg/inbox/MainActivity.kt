package dev.dnbg.inbox

import android.Manifest
import android.content.pm.ApplicationInfo
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.getValue
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import com.google.firebase.FirebaseApp
import com.google.firebase.messaging.FirebaseMessaging
import java.io.File
import kotlin.io.encoding.Base64
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val inbox = (application as InboxApp).inbox
        probe()
        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.STARTED) { inbox.follow() }
        }
        setContent {
            val machines by inbox.machines.collectAsStateWithLifecycle()
            InboxTheme {
                InboxScreen(machines, inbox::add, inbox::remove, inbox::press, inbox::draft, inbox::dismiss)
            }
        }
    }

    /** For the test send of https://github.com/dbaggott/dnbg-plugins/issues/304: `adb shell run-as` reads the file. */
    private fun probe() {
        if (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE == 0 || FirebaseApp.getApps(this).isEmpty()) return
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 0)
        FirebaseMessaging.getInstance().token.addOnSuccessListener {
            File(filesDir, "probe").writeText("$it\n${Base64.encode((application as InboxApp).phone.publicKey)}\n")
        }
    }
}
