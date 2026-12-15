package dev.dnbg.inbox

import android.app.RemoteInput
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.work.CoroutineWorker
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.OutOfQuotaPolicy
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import androidx.work.workDataOf
import java.io.File
import java.util.UUID
import kotlinx.serialization.Serializable

/** A press made on a notification. */
@Serializable
data class NotificationPress(
    val host: String,
    val card: String,
    /** The agent's title. */
    val agent: String,
    val button: CardButton,
    /** What the operator typed or chose. */
    val input: String? = null,
)

/**
 * The presses made on notifications, each in a file of [folder] from the press
 * to its result. Android may end the app at any time and then start the press's
 * job again, so the file's name says whether the press was sent, and one that
 * was is never sent again.
 */
class NotificationPresses(private val folder: File, private val inbox: Inbox, private val notifications: Notifications) {
    /** Takes a press, and returns the id to [run] it by. */
    fun accept(press: NotificationPress): String {
        val id = UUID.randomUUID().toString()
        folder.mkdirs()
        ready(id).replace(wire.encodeToString(NotificationPress.serializer(), press))
        return id
    }

    /** Sends the press [id], unless an earlier run did, and shows what came of it. */
    suspend fun run(id: String) {
        val first = ready(id).renameTo(sent(id))
        if (!sent(id).exists()) return
        val press = wire.decodeFromString(NotificationPress.serializer(), sent(id).readText())
        val outcome = if (first) {
            inbox.send(press)
        } else {
            Outcome.Lost("Android stopped the app before the answer came")
        }
        inbox.keep(press, outcome)
        notifications.end(press.host, press.card, press.button.label, outcome)
        sent(id).delete()
    }

    private fun ready(id: String) = File(folder, "$id.ready")
    private fun sent(id: String) = File(folder, "$id.sent")
}

/** Gets the press of a notification's button, once the phone is unlocked. */
class PressReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val app = context.applicationContext as InboxApp
        val shown = Notifications.shownIn(intent.extras) ?: return
        val button = shown.content.buttons.find { it.id == intent.getStringExtra(EXTRA_BUTTON) } ?: return
        val input = when (button.input) {
            "text" -> RemoteInput.getResultsFromIntent(intent)?.getCharSequence(INPUT_TEXT)?.toString() ?: return
            "duration" -> Notifications.SNOOZE
            else -> null
        }
        if (!app.notifications.begin(shown, button)) return
        val id = app.presses.accept(NotificationPress(shown.host, shown.card, shown.content.title, button, input))
        // A receiver's own time is too short for a merge.
        WorkManager.getInstance(context).enqueue(
            OneTimeWorkRequestBuilder<PressWorker>()
                .setInputData(workDataOf(PressWorker.ID to id))
                .setExpedited(OutOfQuotaPolicy.RUN_AS_NON_EXPEDITED_WORK_REQUEST)
                .build(),
        )
    }
}

/** Runs one press. It never asks to be run again, and [NotificationPresses] covers Android doing so by itself. */
class PressWorker(context: Context, parameters: WorkerParameters) : CoroutineWorker(context, parameters) {
    override suspend fun doWork(): Result {
        (applicationContext as InboxApp).presses.run(inputData.getString(ID)!!)
        return Result.success()
    }

    companion object {
        const val ID = "press"
    }
}
