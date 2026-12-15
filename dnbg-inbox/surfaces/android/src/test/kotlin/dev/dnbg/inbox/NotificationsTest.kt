package dev.dnbg.inbox

import android.app.Notification
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import java.io.IOException
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.time.Duration.Companion.hours
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf

private const val HOST = "enoki.ts.net"

@RunWith(RobolectricTestRunner::class)
class NotificationsTest {
    @get:Rule
    val folder = TemporaryFolder()

    private val context: Context get() = RuntimeEnvironment.getApplication()
    private val manager get() = context.getSystemService(NotificationManager::class.java)
    private var clock = 10_000L
    private lateinit var notifications: Notifications

    /** The app's next start, on what the last one kept. */
    private fun restart() {
        notifications = Notifications(context, folder.root.resolve("notifications.json")) { clock }
    }

    @Before
    fun start() = restart()

    private val reply = CardButton("reply", "Reply", "text")
    private val dismiss = CardButton("dismiss", "Dismiss")
    private val snooze = CardButton("snooze", "Snooze", "duration")
    private val merge = CardButton("merge", "Merge")

    private fun card(id: String, vararg buttons: CardButton = arrayOf(reply, dismiss, snooze), command: String? = null) =
        SnapshotCard("t1:7:w1:$id", CardContent("orchard", "orchard / 1", "Text of $id", command, buttons.toList()))

    private fun bare(id: String) = SnapshotCard("t1:7:w1:$id")

    private fun apply(vararg cards: SnapshotCard, at: Long = ++clock, leftOut: Int = 0) =
        notifications.apply(HOST, snapshot(*cards, at = at, leftOut = leftOut))

    private fun snapshot(vararg cards: SnapshotCard, at: Long = ++clock, leftOut: Int = 0) =
        Snapshot(machine = HOST, at = at, cards = cards.toList(), leftOut = leftOut)

    private fun text(n: Notification) = n.extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()
    private fun labels(n: Notification) = n.actions.orEmpty().map { it.title.toString() }

    private fun showing(): Map<String?, Notification> = manager.activeNotifications.associate { Notifications.shownIn(it.notification.extras)?.card?.substringAfterLast(':') to it.notification }
    private fun shown(id: String) = Notifications.shownIn(showing()[id]!!.extras)!!
    private fun swipe(id: String) = manager.activeNotifications.single { it.tag == "$HOST t1:7:w1:$id" }.let { manager.cancel(it.tag, it.id) }

    /** Whether posting [n] over one that shows makes a sound. */
    private fun silentOverAnother(n: Notification) = n.flags and Notification.FLAG_ONLY_ALERT_ONCE != 0

    @Test
    fun `a new card gets a notification with its agent, place and text, and an old one none`() {
        apply(card("a"))
        val a = showing().getValue("a")
        assertEquals("orchard", a.extras.getString(Notification.EXTRA_TITLE))
        assertEquals("tab 1 · enoki", a.extras.getCharSequence(Notification.EXTRA_SUB_TEXT).toString())
        assertEquals("Text of a", text(a))
        assertEquals(listOf("Reply", "Dismiss", "Snooze 1h"), labels(a))
        assertTrue(a.actions.all { it.isAuthenticationRequired })

        swipe("a")
        restart()
        apply(card("a"), card("b"))
        assertEquals(setOf("b"), showing().keys)
    }

    @Test
    fun `a notification goes with its card, and its machine`() {
        apply(card("a"), card("b"))
        apply(card("b"))
        assertEquals(setOf("b"), showing().keys)
        notifications.apply("cremini.ts.net", Snapshot(machine = "cremini.ts.net", at = 1, cards = listOf(card("c")), leftOut = 0))
        notifications.forget(HOST)
        assertEquals(setOf("c"), showing().keys)
    }

    @Test
    fun `a card the open app has shown gets none`() {
        notifications.shown(HOST, setOf(card("a").id))
        apply(card("a"), card("b"))
        assertEquals(setOf("b"), showing().keys)
    }

    @Test
    fun `a notification holds the whole ask, and Merge's command above it`() {
        // Android keeps 1024 characters of a notification's text.
        val ask = (1..40).joinToString("\n") { "Line $it of the ask." }
        fun big(id: String) = showing().getValue(id).extras.getCharSequence(Notification.EXTRA_BIG_TEXT).toString()
        fun long(id: String, vararg buttons: CardButton) = card(id, *buttons, command = "gh pr merge 5").let { it.copy(content = it.content!!.copy(text = ask)) }
        apply(long("a", reply), long("b", reply, merge))
        assertEquals("$ask\n\ngh pr merge 5", big("a"))
        assertEquals("gh pr merge 5\n\n$ask", big("b"))
    }

    @Test
    fun `while cards are left out, no notification goes and no card is forgotten`() {
        apply(card("a"), card("b"), bare("c"))
        swipe("b")
        apply(card("d"), leftOut = 3)
        assertEquals(setOf("a", "d", null), showing().keys)
        apply(card("a"), card("b"), bare("c"), card("d"))
        assertEquals("neither the swiped card nor the counted one is new", setOf("a", "d", null), showing().keys)
        assertEquals("1 more card", showing().getValue(null).extras.getString(Notification.EXTRA_TITLE))
        apply(leftOut = 4)
        apply(card("d"))
        assertEquals(setOf("d"), showing().keys)
    }

    @Test
    fun `a card that left and came back, as after a snooze, gets one again`() {
        notifications.shown(HOST, setOf(card("a").id))
        apply()
        apply(card("a"))
        assertEquals(setOf("a"), showing().keys)
    }

    @Test
    fun `an older snapshot is ignored`() {
        apply(card("a"), at = 50)
        apply(card("b"), at = 49)
        assertEquals(setOf("a"), showing().keys)
        restart()
        apply(at = 49)
        assertEquals(setOf("a"), showing().keys)
    }

    @Test
    fun `a swiped card does not come back when its buttons change`() {
        apply(card("a"))
        swipe("a")
        apply(card("a", reply, dismiss, snooze, merge))
        assertTrue(showing().isEmpty())
    }

    @Test
    fun `a showing notification gains Merge, with its command, without a sound`() {
        apply(card("a"))
        apply(card("a", reply, dismiss, snooze, merge, command = "gh pr merge 5"))
        val a = showing().getValue("a")
        assertEquals(listOf("Merge", "Reply", "Dismiss"), labels(a))
        assertTrue(a.extras.getCharSequence(Notification.EXTRA_BIG_TEXT).toString().contains("gh pr merge 5"))
        assertTrue(silentOverAnother(a))
    }

    @Test
    fun `a card without its content keeps its notification, and a new one is counted`() {
        apply(card("a", merge))
        apply(bare("a"), bare("b"), bare("c"), card("d"))
        assertEquals(listOf("Merge"), labels(showing().getValue("a")))
        assertEquals(setOf("a", "d", null), showing().keys)
        assertEquals("2 more cards", showing().getValue(null).extras.getString(Notification.EXTRA_TITLE))
        apply(card("a", merge), bare("b"), card("d"))
        assertEquals("1 more card", showing().getValue(null).extras.getString(Notification.EXTRA_TITLE))
        apply(card("a", merge), card("d"))
        assertEquals(setOf("a", "d"), showing().keys)
    }

    @Test
    fun `the buttons answer the ask first, and a picker shows all of its options or none`() {
        fun options(n: Int) = (1..n).map { CardButton("option-$it-ab", "Option $it") }
        val typed = CardButton("option-9-ab", "Type something else", "text")
        fun check(want: List<CardButton>, vararg buttons: CardButton) = assertEquals(want, notificationButtons(buttons.toList()))
        // Question and check, merge, and merge that nothing can run; error and stopped; blocked with no picker.
        check(listOf(reply, dismiss, snooze), reply, dismiss, snooze)
        check(listOf(merge, reply, dismiss), reply, dismiss, snooze, merge)
        check(listOf(dismiss, snooze), dismiss, snooze)
        check(listOf(snooze), snooze)
        // Blocked on a picker.
        val (two, three, four) = listOf(options(2), options(3), options(4))
        check(two + snooze, *two.toTypedArray(), snooze)
        check(two + typed, *two.toTypedArray(), typed, snooze)
        check(listOf(two[0], typed, snooze), two[0], typed, snooze)
        check(three, *three.toTypedArray(), typed, snooze)
        check(listOf(snooze), *four.toTypedArray(), typed, snooze)
    }

    @Test
    fun `a press shows that it runs, turns off the buttons, and then shows its result`() {
        apply(card("a"))
        clock += 1_000
        assertTrue(notifications.begin(shown("a"), dismiss))
        assertEquals("Dismiss: running…", text(showing().getValue("a")))
        assertTrue(labels(showing().getValue("a")).isEmpty())
        assertFalse("a second press", notifications.begin(shown("a"), dismiss))

        apply(card("a", reply, dismiss, snooze, merge))
        assertTrue("another card's push while it runs", labels(showing().getValue("a")).isEmpty())

        notifications.end(HOST, shown("a").card, "Dismiss", Outcome.Lost("timeout"))
        assertTrue(text(showing().getValue("a"))!!.startsWith("Dismiss: no answer (timeout)"))
        assertTrue(labels(showing().getValue("a")).isEmpty())
        apply(card("a"))
        assertEquals(listOf("Reply", "Dismiss", "Snooze 1h"), labels(showing().getValue("a")))
        assertTrue("the result stays", text(showing().getValue("a"))!!.startsWith("Dismiss: no answer"))

        clock += 1_000
        assertTrue(notifications.begin(shown("a"), dismiss))
        notifications.end(HOST, shown("a").card, "Dismiss", Outcome.Failed("no Herdr"))
        assertEquals("Dismiss: no Herdr", text(showing().getValue("a")))
        assertEquals("a press that failed can be made again", 3, labels(showing().getValue("a")).size)
    }

    @Test
    fun `a result does not bring back a notification that is gone`() {
        apply(card("a"))
        apply()
        notifications.end(HOST, card("a").id, "Reply", Outcome.Stale)
        assertTrue(showing().isEmpty())
    }

    @Test
    fun `a button that has just appeared ignores a press, and sent text is never ignored`() {
        apply(card("a"))
        assertFalse(notifications.begin(shown("a"), dismiss))
        clock += 1_000
        apply(card("a", reply, dismiss, snooze, merge))
        assertFalse(notifications.begin(shown("a"), merge))
        assertTrue(notifications.begin(shown("a"), reply))
    }

    @Test
    fun `tapping a notification opens its card`() {
        apply(card("a"))
        val intent: Intent = shadowOf(showing().getValue("a").contentIntent).savedIntent
        assertEquals(MainActivity::class.java.name, intent.component!!.className)
        assertEquals(listOf(HOST, card("a").id), listOf(EXTRA_HOST, EXTRA_CARD).map(intent::getStringExtra))
    }

    /** A machine that answers every press with [outcome]. */
    private class FakeServer(private val outcome: Outcome) : Server {
        val presses = CopyOnWriteArrayList<ActRequest>()
        var cards: suspend () -> ItemList = { ItemList(items = emptyList()) }
        override suspend fun cards() = this.cards.invoke()
        override suspend fun press(request: ActRequest) = outcome.also { presses += request }
        override suspend fun register(request: RegisterRequest) = Unit
        override suspend fun unregister(request: UnregisterRequest) = Unit
    }

    private val inboxFile by lazy { folder.root.resolve("inbox.json") }
    private val pressFolder by lazy { folder.root.resolve("presses") }
    private val typed get() = NotificationPress(HOST, card("a").id, "orchard", reply, "Drop it")

    /** Runs [body] with the app's inbox as the app's process starts it, closed. */
    private fun process(server: Server, body: suspend CoroutineScope.(Inbox, NotificationPresses) -> Unit) = runBlocking {
        val running = Job(coroutineContext[Job])
        val inbox = Inbox(Store(inboxFile), CoroutineScope(coroutineContext + running), interval = 50.milliseconds) { server }
        body(inbox, NotificationPresses(pressFolder, inbox, notifications))
        running.cancelAndJoin()
    }

    /** Runs [body] with the app in front, on a machine that lists nothing yet and is next read only when asked. */
    private fun inFront(body: suspend CoroutineScope.(Inbox, FakeServer) -> Unit) = runBlocking {
        val server = FakeServer(Outcome.Done(null))
        val running = Job(coroutineContext[Job])
        val scope = CoroutineScope(coroutineContext + running)
        val pushes = object : Pushes {
            override val phone = "phone"
            override suspend fun registration() = null
            override fun shown(host: String, ids: Set<String>) = notifications.shown(host, ids)
            override fun removed(host: String) = notifications.forget(host)
        }
        Store(inboxFile).save(Saved(listOf(SavedMachine(HOST))))
        val inbox = Inbox(Store(inboxFile), scope, interval = 1.hours, pushes = pushes) { server }
        scope.launch { inbox.follow() }
        withTimeout(5.seconds) { inbox.machines.first { it.single().link == Link.Reachable } }
        body(inbox, server)
        running.cancelAndJoin()
    }

    /** Brings the notifications in line as a push does, to the end. */
    private suspend fun push(inbox: Inbox, snapshot: Snapshot) = coroutineScope { bringInLine(HOST, snapshot, inbox, notifications, this) }

    @Test
    fun `a push with the app in front makes it read the list, and what that brings does not notify`() = inFront { inbox, server ->
        val item = Examples.list("item-list.json").items.first()
        val listed = card("a").copy(id = item.id)
        server.cards = { ItemList(items = listOf(item)) }
        push(inbox, snapshot(listed))
        assertEquals(listOf(item), inbox.machines.value.single().items)
        assertTrue(showing().isEmpty())
        apply(listed)
        assertTrue("at the next snapshot", showing().isEmpty())
    }

    @Test
    fun `with the app in front, a card that the read does not bring notifies only if a later push has it`() = inFront { inbox, _ ->
        push(inbox, snapshot(card("a")))
        assertTrue(showing().isEmpty())
        apply(card("a"))
        assertEquals(setOf("a"), showing().keys)
    }

    @Test
    fun `with the app in front, a push whose read fails notifies`() = inFront { inbox, server ->
        server.cards = { throw IOException("no route") }
        push(inbox, snapshot(card("a"), bare("b")))
        assertEquals(setOf("a", null), showing().keys)
    }

    @Test
    fun `a push notifies when the app leaves the front before the list is read`() = runBlocking {
        val server = FakeServer(Outcome.Done(null))
        Store(inboxFile).save(Saved(listOf(SavedMachine(HOST))))
        process(server) { inbox, _ ->
            val front = launch { inbox.follow() }
            withTimeout(5.seconds) { inbox.machines.first { it.single().link == Link.Reachable } }
            val asked = CompletableDeferred<Unit>()
            server.cards = { asked.complete(Unit); awaitCancellation() }
            val pushed = launch { push(inbox, snapshot(card("a"))) }
            asked.await()
            front.cancelAndJoin()
            withTimeout(5.seconds) { pushed.join() }
            assertEquals(setOf("a"), showing().keys)
        }
    }

    private fun keptWhenClosed(outcome: Outcome, reason: String, mayHaveArrived: Boolean = false) {
        Store(inboxFile).save(Saved(listOf(SavedMachine(HOST, ItemList(items = emptyList()), 1))))
        apply(card("a"))
        val server = FakeServer(outcome)
        process(server) { _, presses -> presses.run(presses.accept(typed)) }
        assertEquals(listOf(ActRequest(card("a").id, "reply", "Drop it")), server.presses)
        assertNotNull(showing()["a"])

        apply()
        assertNull(showing()["a"])
        process(server) { inbox, _ ->
            val front = launch { inbox.follow() }
            val open = withTimeout(5.seconds) { inbox.machines.first { it.single().link == Link.Reachable } }.single()
            assertEquals(listOf(Unsent(1, "orchard", "reply", "Reply", "Drop it", reason, mayHaveArrived)), open.left)
            front.cancelAndJoin()
        }
    }

    @Test
    fun `a stale reply is in the queue when the app is opened, with its text`() =
        keptWhenClosed(Outcome.Stale, "nothing was done, because the card had changed")

    @Test
    fun `a failed reply is in the queue when the app is opened, with its text`() =
        keptWhenClosed(Outcome.Failed("no Herdr"), "no Herdr")

    @Test
    fun `a lost reply is in the queue when the app is opened, with its text`() =
        keptWhenClosed(Outcome.Lost("timeout"), "no answer (timeout), so it may already have reached the agent", mayHaveArrived = true)

    @Test
    fun `a press that was done leaves nothing in the queue`() {
        Store(inboxFile).save(Saved(listOf(SavedMachine(HOST))))
        process(FakeServer(Outcome.Done(null))) { inbox, presses ->
            presses.run(presses.accept(typed))
            assertTrue(inbox.machines.value.single().unsent.isEmpty())
        }
        assertTrue(pressFolder.list()!!.isEmpty())
    }

    @Test
    fun `a press is sent once, though its answer is lost or Android ends the app and runs its job again`() {
        Store(inboxFile).save(Saved(listOf(SavedMachine(HOST))))
        val lost = FakeServer(Outcome.Lost("timeout"))
        process(lost) { _, presses ->
            val id = presses.accept(typed)
            presses.run(id)
            presses.run(id)
        }
        assertEquals(1, lost.presses.size)

        // The app ends after the press was sent and before its answer.
        val ended = object : Server by lost {
            override suspend fun press(request: ActRequest): Outcome {
                lost.press(request)
                throw InterruptedException()
            }
        }
        lateinit var id: String
        process(ended) { _, presses ->
            id = presses.accept(typed)
            runCatching { presses.run(id) }
        }
        process(lost) { inbox, presses ->
            presses.run(id)
            assertTrue(inbox.machines.value.single().unsent.any { it.reason!!.contains("Android stopped the app") })
        }
        assertEquals(2, lost.presses.size)
    }
}
