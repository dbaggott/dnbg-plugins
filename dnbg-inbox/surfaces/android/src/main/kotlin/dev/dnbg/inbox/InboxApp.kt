package dev.dnbg.inbox

import android.app.Application
import android.util.Log
import com.google.firebase.FirebaseApp
import com.google.firebase.messaging.FirebaseMessaging
import java.io.File
import java.io.IOException
import java.security.GeneralSecurityException
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlin.io.encoding.Base64
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient

/** Holds the inbox and its notifications, so that a press outlives the screen it was made on. */
class InboxApp : Application(), CoroutineScope by MainScope() {
    private val phone by lazy { Phone.load(File(filesDir, "phone.json")) }

    val notifications by lazy { Notifications(this, File(filesDir, "notifications.json")) }

    val inbox by lazy {
        val http = OkHttpClient()
        Inbox(Store(File(filesDir, "inbox.json")), this, pushes = pushes) { host -> HttpServer.at(host, http) }
    }

    val presses by lazy { NotificationPresses(File(filesDir, "presses"), inbox, notifications) }

    private val pushes = object : Pushes {
        override val phone get() = this@InboxApp.phone.id

        override suspend fun registration(): RegisterRequest? {
            // A build without a Firebase config has no pushes.
            if (FirebaseApp.getApps(this@InboxApp).isEmpty()) return null
            return RegisterRequest(phone, pushToken(), Base64.encode(this@InboxApp.phone.publicKey))
        }

        override fun shown(host: String, ids: Set<String>) = notifications.shown(host, ids)

        override fun removed(host: String) = notifications.forget(host)
    }

    /** Opens a push, the base64 of a sealed snapshot, and brings the notifications in line with it. */
    fun receive(data: String) {
        val snapshot = try {
            parseSnapshot(phone.open(Base64.decode(data)).decodeToString())
        } catch (e: GeneralSecurityException) {
            return unreadable(e)
        } catch (e: IllegalArgumentException) {
            // Not base64, not a snapshot, or one of another version.
            return unreadable(e)
        }
        val machine = inbox.machines.value.find { it.host.equals(snapshot.machine, ignoreCase = true) } ?: return
        bringInLine(machine.host, snapshot, inbox, notifications, this)
    }

    private fun unreadable(e: Exception) {
        Log.w("Inbox", "a push could not be read", e)
    }
}

/**
 * Brings the notifications of [host] in line with [snapshot]. With the app in
 * front, that machine's list is read at once, in [scope], and the new cards
 * notify only if that fails.
 */
fun bringInLine(host: String, snapshot: Snapshot, inbox: Inbox, notifications: Notifications, scope: CoroutineScope) {
    val inFront = inbox.inFront(host)
    notifications.apply(host, snapshot, holdNew = inFront)
    if (inFront) {
        scope.launch {
            if (!inbox.readNow(host)) withContext(Dispatchers.IO) { notifications.apply(host, snapshot) }
        }
    }
}

private suspend fun pushToken(): String = suspendCancellableCoroutine { waiting ->
    FirebaseMessaging.getInstance().token
        .addOnSuccessListener { waiting.resume(it) }
        .addOnFailureListener { waiting.resumeWithException(IOException(it.message, it)) }
}
