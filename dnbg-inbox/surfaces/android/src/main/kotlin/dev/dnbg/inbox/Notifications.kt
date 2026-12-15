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

/** Android keeps no more of a notification's text, in characters. */
private const val MAX_TEXT = 1024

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

/**
 * What the notification of [item], read in a list, shows: the same as a push
 * of it. The operator reads the whole of what Merge runs before pressing it, so
 * a command that is too long goes, and Merge with it.
 */
fun pushCard(item: Item): PushCard {
    val buttons = item.actions.filter { it.kind == "effect" && it.scope == "item" }.map { CardButton(it.id, it.label, it.input) }
    val unreadable = item.ask.command.orEmpty().length > MAX_TEXT && buttons.any { it.id == "merge" }
    return PushCard(
        id = item.id,
        title = agentTitle(item.agent),
        where = item.agent.where,
        text = cut(item.ask.text.trim()),
        command = if (unreadable) null else item.ask.command?.let(::cut),
        buttons = if (unreadable) buttons.filter { it.id != "merge" } else buttons,
    )
}

private fun cut(text: String) = if (text.length <= MAX_TEXT) text else text.take(MAX_TEXT - 1) + "…"

/** The terminal of the card [id]. */
private fun terminal(id: String) = id.split(':').dropLast(3).joinToString(":")

/** A card's notification as it shows. */
@Serializable
data class Shown(
    val host: String,
    val card: PushCard,
    /** When it was first posted, in Unix milliseconds. */
    val posted: Long,
    /** When its buttons last changed. */
    val changed: Long = posted,
    val press: State = State.NONE,
    /** What came of the last press, or that it runs. */
    val result: String? = null,
) {
    enum class State { NONE, RUNNING, ENDED }

    /** None while a press runs, nor once it ended, until a push or a list shows that the card is still there. */
    val buttons: List<CardButton> get() = if (press == State.NONE) notificationButtons(card.buttons) else emptyList()
}

/**
 * The cards' notifications. A push is one change to one machine's cards, and a
 * list says all of them. Either is applied to a card only if it is newer than
 * what is known of that card, so they can come late, twice and in any order. A
 * card that is new gets a notification, and one that goes loses its own. A
 * card that is known keeps what it has, none if it was swiped away.
 */
class Notifications(private val context: Context, private val file: File, private val now: () -> Long = System::currentTimeMillis) {
    /** What is known of a machine's cards. */
    @Serializable
    private data class Known(
        /** The revision of the last list applied, or 0 before the first. */
        val list: Long = 0,
        /** What that list could not read, each with the revision of the last list that did. */
        val unread: Map<String, Long> = emptyMap(),
        /** The cards that are there, by id, and those that a push has said are gone since the last list. */
        val cards: Map<String, Card> = emptyMap(),
    ) {
        /** The revision of the last list that says whether [card], an id, is there and what it shows. */
        fun listed(card: String): Long = unread[card] ?: unread[terminal(card)] ?: list

        fun isThere(card: String) = cards[card]?.there == true
    }

    @Serializable
    private data class Card(
        val there: Boolean,
        /** The revision of its last push, or 0 when a list as new has said the same since. */
        val push: Long = 0,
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
     * Applies [push] to the notifications of [host], and reports whether it said
     * anything new. With [holdNew], a card that would notify is passed over, and
     * still would at the next call, which can be with the same push.
     */
    @Synchronized
    fun apply(host: String, push: Push, holdNew: Boolean = false): Boolean {
        val last = known[host] ?: Known()
        fun isNews(card: String) = push.revision > maxOf(last.listed(card), last.cards[card]?.push ?: 0)
        val cards = last.cards.toMutableMap()
        val gone = push.gone.filter(::isNews)
        for (id in gone) {
            manager.cancel(tag(host, id), 0)
            cards[id] = Card(there = false, push.revision)
        }
        val card = push.card?.takeIf { isNews(it.id) }
        if (card != null && (last.isThere(card.id) || !holdNew)) {
            if (last.isThere(card.id)) update(showing(host)[card.id], card) else post(Shown(host, card, posted = now()))
            cards[card.id] = Card(there = true, push.revision)
        }
        save(host, last.copy(cards = cards))
        return gone.isNotEmpty() || card != null
    }

    /**
     * Applies [list] to the notifications of [host]. With [seen], the open app
     * shows its cards, so they get no notification. What the list could not
     * read stays as it is.
     */
    @Synchronized
    fun apply(host: String, list: ItemList, seen: Boolean) {
        val revision = list.revision ?: return
        val last = known[host] ?: Known()
        if (revision < last.list) return
        val items = list.items.associateBy { it.id }
        val showing = showing(host)
        val cards = last.cards.toMutableMap()
        for (id in last.cards.keys + items.keys + showing.keys) {
            val push = last.cards[id]?.push ?: 0
            if (terminal(id) in list.unread || push > revision) continue
            val item = items[id]
            if (item == null) {
                manager.cancel(tag(host, id), 0)
                cards -= id
                continue
            }
            when {
                !last.isThere(id) -> if (!seen) post(Shown(host, pushCard(item), posted = now()))
                id !in list.unread -> update(showing[id], pushCard(item), reflectsPress = id !in list.pressed)
            }
            cards[id] = Card(there = true, if (id in list.unread) push else 0)
        }
        save(host, Known(revision, list.unread.associateWith(last::listed), cards))
    }

    /** Shows [card] in place of what [shown] does, if that still shows. Its buttons come back after a press that [card] reflects. */
    private fun update(shown: Shown?, card: PushCard, reflectsPress: Boolean = true) {
        if (shown == null) return
        val next = shown.copy(card = card, press = if (shown.press == Shown.State.RUNNING || !reflectsPress) shown.press else Shown.State.NONE)
        if (next != shown) post(if (next.buttons == shown.buttons) next else next.copy(changed = now()))
    }

    /** Takes away everything of [host]. */
    @Synchronized
    fun forget(host: String) {
        showing(host).keys.forEach { manager.cancel(tag(host, it), 0) }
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
        val current = showing(shown.host)[shown.card.id] ?: return true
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
        if (known[host]?.isThere(card) != true) return
        val lost = if (outcome is Outcome.Lost) " Tap to see whether the card is still there." else ""
        val press = if (outcome is Outcome.Failed) Shown.State.NONE else Shown.State.ENDED
        post(current.copy(press = press, result = pressText(label, outcome) + lost, changed = now()))
    }

    private fun showing(host: String): Map<String, Shown> = manager.activeNotifications
        .filter { it.tag?.startsWith(tag(host, "")) == true }
        .mapNotNull { shownIn(it.notification.extras) }
        .associateBy { it.card.id }

    // No host has a space in it.
    private fun tag(host: String, card: String) = "$host $card"

    private fun post(shown: Shown) {
        val (host, card) = shown
        // Android shows only the first lines of a long text, and the operator
        // reads what Merge runs before pressing it.
        val ask = listOf(card.text, card.command).let { if (card.buttons.any { b -> b.id == "merge" }) it.reversed() else it }
        val lines = (listOf(shown.result) + ask).filterNotNull()
        val extras = Bundle().apply { putShown(shown) }
        val built = builder(host, card.id)
            .setContentTitle(card.title)
            .setSubText(placeLine(host, card.title, card.where))
            .setContentText(shown.result ?: card.text)
            .setStyle(Notification.BigTextStyle().bigText(lines.joinToString("\n\n")))
            .setWhen(shown.posted)
            .addExtras(extras)
        shown.buttons.forEach { built.addAction(action(shown, it)) }
        manager.notify(tag(host, card.id), 0, built.build())
    }

    /** Only a new notification makes a sound, not a change to one. */
    private fun builder(host: String, card: String): Notification.Builder = Notification.Builder(context, CHANNEL)
        .setSmallIcon(R.drawable.notification)
        .setOnlyAlertOnce(true)
        .setContentIntent(
            PendingIntent.getActivity(
                context,
                0,
                Intent(context, MainActivity::class.java).setData(uri(host, card)).putExtra(EXTRA_HOST, host).putExtra(EXTRA_CARD, card),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            ),
        )

    private fun action(shown: Shown, button: CardButton): Notification.Action {
        val takesText = button.input == "text"
        val intent = Intent(context, PressReceiver::class.java)
            .setData(uri(shown.host, shown.card.id, button.id))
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

    private fun save(host: String, next: Known) {
        if (next != known[host]) save(known + (host to next))
    }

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
