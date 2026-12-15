package dev.dnbg.inbox

import android.Manifest
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    private val app get() = application as InboxApp
    private var notified by mutableStateOf(true)
    private var opened by mutableStateOf<Key?>(null)
    private val askToNotify = registerForActivityResult(ActivityResultContracts.RequestPermission()) { notified = app.notifications.allowed }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val inbox = app.inbox
        if (savedInstanceState == null) {
            open(intent)
            // Android shows the question at most twice, whatever the app asks.
            if (Build.VERSION.SDK_INT >= 33 && !app.notifications.allowed) askToNotify.launch(Manifest.permission.POST_NOTIFICATIONS)
        }
        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.STARTED) { inbox.follow() }
        }
        setContent {
            val machines by inbox.machines.collectAsStateWithLifecycle()
            InboxTheme {
                InboxScreen(
                    machines, inbox::add, inbox::remove, inbox::press, inbox::draft, inbox::dismiss,
                    onAllowNotifications = if (notified) null else ::openNotificationSettings,
                    opened = opened,
                    onOpened = { opened = null },
                )
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        open(intent)
    }

    // Also on the way back from Android's settings.
    override fun onResume() {
        super.onResume()
        notified = app.notifications.allowed
    }

    /** Brings the card whose notification started [intent] into view. */
    private fun open(intent: Intent) {
        val host = intent.getStringExtra(EXTRA_HOST) ?: return
        val card = intent.getStringExtra(EXTRA_CARD) ?: return
        opened = Key(host, card)
    }

    private fun openNotificationSettings() {
        startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName))
    }
}
