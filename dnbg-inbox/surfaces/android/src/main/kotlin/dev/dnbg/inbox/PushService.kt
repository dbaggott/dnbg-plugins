package dev.dnbg.inbox

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import kotlin.io.encoding.Base64

/** The first check of https://github.com/dbaggott/dnbg-plugins/issues/304: shows what a test push holds. */
class PushService : FirebaseMessagingService() {
    override fun onMessageReceived(message: RemoteMessage) {
        val text = (application as InboxApp).phone.open(Base64.decode(message.data.getValue("snapshot"))).decodeToString()
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel("cards", "Cards", NotificationManager.IMPORTANCE_HIGH))
        manager.notify(
            1,
            Notification.Builder(this, "cards").setSmallIcon(R.drawable.ic_launcher_foreground)
                .setContentTitle("Test push").setContentText(text).build(),
        )
    }
}
