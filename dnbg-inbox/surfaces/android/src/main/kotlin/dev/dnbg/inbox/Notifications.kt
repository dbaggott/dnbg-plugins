package dev.dnbg.inbox

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.RemoteInput
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Bundle
import java.io.File
import kotlinx.serialization.Serializable

private const val CHANNEL = "cards"
private const val MAX_BUTTONS = 3

/** How long a button ignores presses after it appeared, so that one can't land on a button that took another's place. */
private const val SETTLE_MILLIS = 500L

// Each notification carries itself, so that it can be drawn again with a
// change, and each of its buttons carries it for the press.
private const val EXTRA_SHOWN = "dev.dnbg.inbox.shown"
const val EXTRA_BUTTON = "dev.dnbg.inbox.button"
const val EXTRA_HOST = "dev.dnbg.inbox.host"
const val EXTRA_CARD = "dev.dnbg.inbox.card"
const val INPUT_TEXT = "dev.dnbg.inbox.text"

/**
 * The buttons a card's notification has room for: those that answer the ask,
 * then Dismiss, then Snooze. A picker whose plain options do not all fit gets
 * none, since a part of the answers misleads. One that types an answer gets a
 * button only in a place left over.
 */
fun notificationButtons(buttons: List<CardButton>): List<CardButton> {
    fun of(id: String) = buttons.filter { it.id == id }
    val (typed, plain) = buttons.filter { it.id.startsWith("option-") }.partition { it.input == "text" }
    val options = if (plain.size > MAX_BUTTONS) emptyList() else plain + typed
    return (of("merge") + options + of("reply") + of("dismiss") + of("snooze")).take(MAX_BUTTONS)
}

/** A card's notification as it shows. */
@Serializable
data class Shown(
    val host: String,
    val card: String,
    val content: CardContent,
    /** When it was first posted, in Unix milliseconds. */
    val posted: Long,
    /** When its buttons last changed. */
    val changed: Long = posted,
    val press: State = State.NONE,
    /** What came of the last press, or that it runs. */
    val result: String? = null,
) {
    enum class State { NONE, RUNNING, ENDED }

    /** None while a press runs, nor once it ended, until a snapshot shows that the card is still there. */
    val buttons: List<CardButton> get() = if (press == State.NONE) notificationButtons(content.buttons) else emptyList()
}

/**
 * The cards' notifications. Each snapshot brings a machine's in line with it:
 * a card not in the last one gets a notification, and one that is gone loses
 * its own. A card in the last one keeps what it has, none if it was swiped
 * away.
 */
class Notifications(private val context: Context, private val file: File, private val now: () -> Long = System::currentTimeMillis) {
    /** What is known of a machine's cards. */
    @Serializable
    private data class Known(
        /** The time of the last snapshot applied, or 0 before the first. */
        val at: Long = 0,
        /** The last snapshot's cards, those it may have left out, and those the open app has shown since. */
        val ids: Set<String> = emptySet(),
        /** Those of [ids] that arrived without saying what they show, so that they are only counted. */
        val counted: Set<String> = emptySet(),
    )

    @Serializable
    private data class Stored(val machines: Map<String, Known>)

    private val manager = context.getSystemService(NotificationManager::class.java).also {
        it.createNotificationChannel(NotificationChannel(CHANNEL, "Cards", NotificationManager.IMPORTANCE_HIGH))
    }

    private var known: Map<String, Known> =
        if (file.exists()) wire.decodeFromString(Stored.serializer(), file.readText()).machines else emptyMap()

    /** Whether Android shows them. */
    val allowed: Boolean
        get() = manager.areNotificationsEnabled() && manager.getNotificationChannel(CHANNEL).importance != NotificationManager.IMPORTANCE_NONE

    /**
     * Brings the notifications of [host] in line with [snapshot]. With
     * [holdNew], its new cards are passed over, and are still new to the next
     * call, which can be with the same snapshot.
     */
    @Synchronized
    fun apply(host: String, snapshot: Snapshot, holdNew: Boolean = false) {
        val last = known[host] ?: Known()
        if (snapshot.at < last.at) return
        val showing = showing(host)
        // A card that is absent may be one of those left out.
        val present = snapshot.cards.map { it.id }.toSet() + if (snapshot.leftOut == 0) emptySet() else last.ids + showing.keys
        val new = present - last.ids
        val ids = if (holdNew) present - new else present
        for (gone in last.ids + showing.keys - present) manager.cancel(tag(host, gone), 0)
        for ((id, content) in snapshot.cards) {
            if (content == null) continue
            val shown = showing[id]
            if (shown != null) {
                val next = shown.copy(content = content, press = if (shown.press == Shown.State.RUNNING) shown.press else Shown.State.NONE)
                if (next != shown) post(if (next.buttons == shown.buttons) next else next.copy(changed = now()))
            } else if (id in new && !holdNew) {
                post(Shown(host, id, content, posted = now()))
            }
        }
        val uncounted = snapshot.cards.filter { it.content == null && it.id in new && !holdNew }.map { it.id }
        val counted = last.counted.intersect(ids) + uncounted
        if (counted.isEmpty()) {
            manager.cancel(countTag(host), 0)
        } else if (uncounted.isNotEmpty() || (counted != last.counted && manager.activeNotifications.any { it.tag == countTag(host) })) {
            postCount(host, counted.size)
        }
        save(known + (host to Known(snapshot.at, ids, counted)))
    }

    /** The open app has shown the cards [ids], so they get no notification. */
    @Synchronized
    fun shown(host: String, ids: Set<String>) {
        val last = known[host] ?: Known()
        // Only snapshots take ids away, and a machine may never send one.
        val all = if (last.at == 0L) ids else last.ids + ids
        if (all != last.ids) save(known + (host to last.copy(ids = all)))
    }

    /** Takes away everything of [host]. */
    @Synchronized
    fun forget(host: String) {
        showing(host).keys.forEach { manager.cancel(tag(host, it), 0) }
        manager.cancel(countTag(host), 0)
        if (host in known) save(known - host)
    }

    /**
     * Shows that a press of [button] on [shown] runs, and reports whether it
     * may: a second press of a notification does not, nor one on a button that
     * has only just appeared.
     */
    @Synchronized
    fun begin(shown: Shown, button: CardButton): Boolean {
        // Gone while the operator unlocked the phone: the server says whether the card is too.
        val current = showing(shown.host)[shown.card] ?: return true
        if (current.press != Shown.State.NONE) return false
        // Typed text was meant for the button that took it.
        if (button.input != "text" && now() - current.changed < SETTLE_MILLIS) return false
        post(current.copy(press = Shown.State.RUNNING, result = pressText(button.label, null)))
        return true
    }

    /** Shows what came of a press of the button [label], if its notification still shows. */
    @Synchronized
    fun end(host: String, card: String, label: String, outcome: Outcome) {
        val current = showing(host)[card] ?: return
        if (card !in known[host]?.ids.orEmpty()) return
        val lost = if (outcome is Outcome.Lost) " Tap to see whether the card is still there." else ""
        val press = if (outcome is Outcome.Failed) Shown.State.NONE else Shown.State.ENDED
        post(current.copy(press = press, result = pressText(label, outcome) + lost, changed = now()))
    }

    private fun showing(host: String): Map<String, Shown> = manager.activeNotifications
        .filter { it.tag?.startsWith(tag(host, "")) == true }
        .mapNotNull { shownIn(it.notification.extras) }
        .associateBy { it.card }

    // No host has a space in it.
    private fun tag(host: String, card: String) = "$host $card"
    private fun countTag(host: String) = tag(host, "")

    private fun post(shown: Shown) {
        val (host, card, content) = shown
        // Android shows only the first lines of a long text, and the operator
        // reads what Merge runs before pressing it.
        val ask = listOf(content.text, content.command).let { if (content.buttons.any { b -> b.id == "merge" }) it.reversed() else it }
        val lines = (listOf(shown.result) + ask).filterNotNull()
        val extras = Bundle().apply { putShown(shown) }
        val built = builder(host, card)
            .setContentTitle(content.title)
            .setSubText(placeLine(host, content.title, content.where))
            .setContentText(shown.result ?: content.text)
            .setStyle(Notification.BigTextStyle().bigText(lines.joinToString("\n\n")))
            .setWhen(shown.posted)
            .addExtras(extras)
        shown.buttons.forEach { built.addAction(action(shown, it)) }
        manager.notify(tag(host, card), 0, built.build())
    }

    private fun postCount(host: String, count: Int) {
        val cards = if (count == 1) "1 more card" else "$count more cards"
        manager.notify(countTag(host), 0, builder(host, card = null).setContentTitle(cards).setSubText(machineName(host)).build())
    }

    /** Only a new notification makes a sound, not a change to one. */
    private fun builder(host: String, card: String?): Notification.Builder = Notification.Builder(context, CHANNEL)
        .setSmallIcon(R.drawable.notification)
        .setOnlyAlertOnce(true)
        .setContentIntent(
            PendingIntent.getActivity(
                context,
                0,
                Intent(context, MainActivity::class.java).setData(uri(host, card.orEmpty())).putExtra(EXTRA_HOST, host).putExtra(EXTRA_CARD, card),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            ),
        )

    private fun action(shown: Shown, button: CardButton): Notification.Action {
        val takesText = button.input == "text"
        val intent = Intent(context, PressReceiver::class.java)
            .setData(uri(shown.host, shown.card, button.id))
            .putExtra(EXTRA_BUTTON, button.id)
            .putExtras(Bundle().apply { putShown(shown) })
        // Android writes the typed text into the intent.
        val mutable = if (takesText) PendingIntent.FLAG_MUTABLE else PendingIntent.FLAG_IMMUTABLE
        val label = if (button.id == "snooze") "${button.label} $SNOOZE" else button.label
        val action = Notification.Action.Builder(
            null as Icon?,
            label,
            PendingIntent.getBroadcast(context, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT or mutable),
        ).setAuthenticationRequired(true)
        if (takesText) action.addRemoteInput(RemoteInput.Builder(INPUT_TEXT).setLabel(button.label).build())
        return action.build()
    }

    /** Tells one intent from another: Android takes two that differ only in their extras for the same. */
    private fun uri(vararg parts: String): Uri =
        Uri.Builder().scheme("inbox").apply { parts.forEach(::appendPath) }.build()

    private fun save(next: Map<String, Known>) {
        known = next
        file.replace(wire.encodeToString(Stored.serializer(), Stored(next)))
    }

    companion object {
        /** How long a notification's Snooze is, in Go's duration syntax. */
        const val SNOOZE = "1h"

        private fun Bundle.putShown(shown: Shown) = putString(EXTRA_SHOWN, wire.encodeToString(Shown.serializer(), shown))

        fun shownIn(extras: Bundle?): Shown? = extras?.getString(EXTRA_SHOWN)?.let { wire.decodeFromString(Shown.serializer(), it) }
    }
}
