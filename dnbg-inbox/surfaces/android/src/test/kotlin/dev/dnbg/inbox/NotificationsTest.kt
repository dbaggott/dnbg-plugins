package dev.dnbg.inbox

import android.app.Notification
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import androidx.work.Configuration
import androidx.work.WorkInfo
import androidx.work.WorkManager
import androidx.work.WorkerFactory
import androidx.work.WorkerParameters
import androidx.work.testing.SynchronousExecutor
import androidx.work.testing.WorkManagerTestInitHelper
import java.io.IOException
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.time.Duration.Companion.hours
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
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

    private fun id(of: String, terminal: String = "t1") = "$terminal:7:w1:$of"

    private fun card(id: String, vararg buttons: CardButton = arrayOf(reply, dismiss, snooze), command: String? = null, terminal: String = "t1") =
        PushCard(id(id, terminal), "orchard", "orchard / 1", "Text of $id", command, buttons.toList())

    private var revision = 100L

    private fun push(card: PushCard, at: Long = ++revision) = notifications.apply(HOST, Push(machine = HOST, revision = at, card = card))

    private fun gone(vararg ids: String, at: Long = ++revision) =
        notifications.apply(HOST, Push(machine = HOST, revision = at, gone = ids.map { id(it) }))

    /** The item that [card] is made from. */
    private fun item(card: PushCard) = Item(
        card.id, Agent(card.id.substringBefore(':'), card.where, card.title, "codex", "idle"), Ask("question", card.text, command = card.command), null,
        card.buttons.map { Action(it.id, it.label, "effect", "item", it.input) } + Action("jump", "Jump", "navigate", "agent"), "label",
    )

    private fun list(vararg cards: PushCard, at: Long? = ++revision, unread: List<String> = emptyList(), pressed: List<String> = emptyList()) =
        ItemList(items = cards.map(::item), revision = at, unread = unread, pressed = pressed)

    private fun read(vararg cards: PushCard, at: Long? = ++revision, unread: List<String> = emptyList(), pressed: List<String> = emptyList(), seen: Boolean = false) =
        notifications.apply(HOST, list(*cards, at = at, unread = unread, pressed = pressed), seen)

    private fun text(n: Notification) = n.extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()
    private fun labels(n: Notification) = n.actions.orEmpty().map { it.title.toString() }

    private fun showing(): Map<String?, Notification> = manager.activeNotifications.associate { Notifications.shownIn(it.notification.extras)?.card?.id?.substringAfterLast(':') to it.notification }
    private fun shown(id: String) = Notifications.shownIn(showing()[id]!!.extras)!!
    private fun swipe(id: String, terminal: String = "t1") = manager.activeNotifications.single { it.tag == "$HOST ${id(id, terminal)}" }.let { manager.cancel(it.tag, it.id) }

    /** Whether posting [n] over one that shows makes a sound. */
    private fun silentOverAnother(n: Notification) = n.flags and Notification.FLAG_ONLY_ALERT_ONCE != 0

    @Test
    fun `a new card gets a notification with its agent, place and text`() {
        push(card("a"))
        val a = showing().getValue("a")
        assertEquals("orchard", a.extras.getString(Notification.EXTRA_TITLE))
        assertEquals("tab 1 · enoki", a.extras.getCharSequence(Notification.EXTRA_SUB_TEXT).toString())
        assertEquals("Text of a", text(a))
        assertEquals(listOf("Reply", "Dismiss", "Snooze 1h"), labels(a))
        assertTrue(a.actions.all { it.isAuthenticationRequired })
        push(card("b"))
        assertEquals(setOf("a", "b"), showing().keys)
    }

    @Test
    fun `a list's card shows what a push of it does`() {
        val ask = Examples.list("item-list.merge.json").items.first()
        assertEquals(parsePush(Examples.text("push.merge.json")).card, pushCard(ask))
        val long = pushCard(ask.copy(ask = ask.ask.copy(text = "x".repeat(2000), command = "y".repeat(1025))))
        assertEquals(1024, long.text.length)
        assertNull(long.command)
        assertFalse(merge in long.buttons)
    }

    @Test
    fun `a notification goes with its card, and its machine`() {
        push(card("a"))
        push(card("b"))
        gone("a")
        assertEquals(setOf("b"), showing().keys)
        notifications.apply("cremini.ts.net", Push(machine = "cremini.ts.net", revision = 1, card = card("c")))
        notifications.forget(HOST)
        assertEquals(setOf("c"), showing().keys)
    }

    @Test
    fun `a card the open app has shown gets none`() {
        read(card("a"), seen = true)
        push(card("a", reply, merge))
        push(card("b"))
        assertEquals(setOf("b"), showing().keys)
    }

    @Test
    fun `a notification holds the whole ask, and Merge's command above it`() {
        // Android keeps 1024 characters of a notification's text.
        val ask = (1..40).joinToString("\n") { "Line $it of the ask." }
        fun big(id: String) = showing().getValue(id).extras.getCharSequence(Notification.EXTRA_BIG_TEXT).toString()
        push(card("a", reply, command = "gh pr merge 5").copy(text = ask))
        push(card("b", reply, merge, command = "gh pr merge 5").copy(text = ask))
        assertEquals("$ask\n\ngh pr merge 5", big("a"))
        assertEquals("gh pr merge 5\n\n$ask", big("b"))
    }

    @Test
    fun `a card that went and came back, as after a snooze, gets one again`() {
        push(card("a"))
        gone("a")
        push(card("a"))
        assertEquals(setOf("a"), showing().keys)
        read()
        read(card("a"))
        assertEquals(setOf("a"), showing().keys)
    }

    @Test
    fun `a push that comes twice, or after a newer one for its card, changes nothing`() {
        push(card("a"), at = 201)
        push(card("a", reply, merge), at = 203)
        assertFalse(push(card("a"), at = 202))
        assertEquals(listOf("Merge", "Reply"), labels(showing().getValue("a")))
        swipe("a")
        restart()
        assertFalse(push(card("a", reply, merge), at = 203))
        assertTrue(showing().isEmpty())

        gone("b", at = 205)
        assertFalse("its arrival, after its removal", push(card("b"), at = 204))
        gone("a", at = 206)
        assertFalse(push(card("a"), at = 203))
        assertTrue(showing().isEmpty())
        push(card("c"), at = 208)
        push(card("d"), at = 207)
        assertEquals("another card's push can be older", setOf("c", "d"), showing().keys)
    }

    @Test
    fun `an old push after a newer list changes nothing`() {
        push(card("b"))
        read(card("a", reply, merge), at = 300)
        assertFalse("of a card settled since", push(card("b"), at = 299))
        assertFalse("of a card that gained Merge", push(card("a"), at = 298))
        assertFalse("of the list's own revision", gone("a", at = 300))
        assertEquals(setOf("a"), showing().keys)
        assertEquals(listOf("Merge", "Reply"), labels(showing().getValue("a")))
    }

    @Test
    fun `an old list after a newer push leaves that push's card as it is`() {
        push(card("went"))
        push(card("a"), at = 301)
        gone("went", at = 302)
        read(card("went"), card("b"), at = 300)
        assertEquals(setOf("a", "b"), showing().keys)
        read(card("went"), card("b"), at = 299)
        read(at = 298)
        assertEquals("a list older than the last", setOf("a", "b"), showing().keys)
        read(card("went"), at = 303)
        assertEquals(setOf("went"), showing().keys)
    }

    @Test
    fun `a list read with the app closed brings the notifications in line with it`() {
        push(card("swiped"))
        push(card("settled"))
        push(card("a"))
        swipe("swiped")
        gone("gone")
        restart()
        read(card("swiped"), card("a", reply, merge), card("missing"))
        assertEquals(setOf("a", "missing"), showing().keys)
        assertEquals(listOf("Merge", "Reply"), labels(showing().getValue("a")))
        assertTrue(silentOverAnother(showing().getValue("a")))
        val kept = folder.root.resolve("notifications.json").readText()
        assertFalse(kept, "settled" in kept || id("gone") in kept)
    }

    @Test
    fun `a list leaves alone the cards of a terminal that the server could not read`() {
        fun other(id: String) = card(id, terminal = "t2")
        push(other("a"))
        push(other("swiped"))
        swipe("swiped", "t2")
        push(card("settled"))
        read(card("b"), other("a"), other("swiped"), at = 300)
        read(card("b"), other("blocked"), at = 400, unread = listOf("t2"))
        assertEquals(setOf("a", "b"), showing().keys)

        push(other("late"), at = 350)
        assertEquals("an older push still notifies", setOf("a", "b", "late"), showing().keys)
        assertFalse("but not one older than the last list that read it", push(other("settled"), at = 299))
        assertFalse("nor of a terminal that was read", push(card("c"), at = 350))
        restart()
        read(card("b"), at = 401, unread = listOf("t2"))
        assertFalse(push(other("settled"), at = 299))
        push(other("swiped"), at = 402)
        assertEquals(setOf("a", "b", "late"), showing().keys)
        read(card("b"), at = 403)
        assertEquals(setOf("b"), showing().keys)
    }

    @Test
    fun `a list that could not compose a card's command leaves its notification with Merge`() {
        push(card("a", reply, merge, command = "gh pr merge 5"))
        read(card("a", reply), card("new", reply), at = 300, unread = listOf(id("a"), id("new")))
        assertEquals(listOf("Merge", "Reply"), labels(showing().getValue("a")))
        assertEquals(setOf("a", "new"), showing().keys)
        push(card("new", reply, merge, command = "gh pr merge 6"), at = 299)
        assertEquals("a push that came late", listOf("Merge", "Reply"), labels(showing().getValue("new")))
        read(card("a", reply), card("new", reply), at = 301)
        assertEquals(listOf("Reply"), labels(showing().getValue("a")))
    }

    @Test
    fun `a list without a revision changes nothing`() {
        push(card("a"))
        read(card("b"), at = null)
        assertEquals(setOf("a"), showing().keys)
    }

    @Test
    fun `a swiped card does not come back when its buttons change`() {
        push(card("a"))
        swipe("a")
        push(card("a", reply, dismiss, snooze, merge))
        assertTrue(showing().isEmpty())
    }

    @Test
    fun `a showing notification gains Merge, with its command, without a sound`() {
        push(card("a"))
        push(card("a", reply, dismiss, snooze, merge, command = "gh pr merge 5"))
        val a = showing().getValue("a")
        assertEquals(listOf("Merge", "Reply", "Dismiss"), labels(a))
        assertTrue(a.extras.getCharSequence(Notification.EXTRA_BIG_TEXT).toString().contains("gh pr merge 5"))
        assertTrue(silentOverAnother(a))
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
        push(card("a"))
        clock += 1_000
        assertTrue(notifications.begin(shown("a"), dismiss))
        assertEquals("Dismiss: running…", text(showing().getValue("a")))
        assertTrue(labels(showing().getValue("a")).isEmpty())
        assertFalse("a second press", notifications.begin(shown("a"), dismiss))

        push(card("a", reply, dismiss, snooze, merge))
        assertTrue("another card's push while it runs", labels(showing().getValue("a")).isEmpty())

        notifications.end(HOST, shown("a").card.id, "Dismiss", Outcome.Lost("timeout"))
        assertTrue(text(showing().getValue("a"))!!.startsWith("Dismiss: no answer (timeout)"))
        assertTrue(labels(showing().getValue("a")).isEmpty())
        read(card("a"), pressed = listOf(id("a")))
        assertTrue("a list that does not reflect the press", labels(showing().getValue("a")).isEmpty())
        read(card("a"))
        assertEquals(listOf("Reply", "Dismiss", "Snooze 1h"), labels(showing().getValue("a")))
        assertTrue("the result stays", text(showing().getValue("a"))!!.startsWith("Dismiss: no answer"))

        clock += 1_000
        assertTrue(notifications.begin(shown("a"), dismiss))
        notifications.end(HOST, shown("a").card.id, "Dismiss", Outcome.Failed("no Herdr"))
        assertEquals("Dismiss: no Herdr", text(showing().getValue("a")))
        assertEquals("a press that failed can be made again", 3, labels(showing().getValue("a")).size)
    }

    @Test
    fun `a result does not bring back a notification that is gone`() {
        push(card("a"))
        gone("a")
        notifications.end(HOST, card("a").id, "Reply", Outcome.Stale)
        assertTrue(showing().isEmpty())
    }

    @Test
    fun `a button that has just appeared ignores a press, and sent text is never ignored`() {
        push(card("a"))
        assertFalse(notifications.begin(shown("a"), dismiss))
        clock += 1_000
        push(card("a", reply, dismiss, snooze, merge))
        assertFalse(notifications.begin(shown("a"), merge))
        assertTrue(notifications.begin(shown("a"), reply))
    }

    @Test
    fun `tapping a notification opens its card`() {
        push(card("a"))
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
            override fun listed(host: String, list: ItemList, seen: Boolean) = notifications.apply(host, list, seen)
            override fun removed(host: String) = notifications.forget(host)
        }
        Store(inboxFile).save(Saved(listOf(SavedMachine(HOST))))
        val inbox = Inbox(Store(inboxFile), scope, interval = 1.hours, pushes = pushes) { server }
        scope.launch { inbox.follow() }
        withTimeout(5.seconds) { inbox.machines.first { it.single().link == Link.Reachable } }
        body(inbox, server)
        running.cancelAndJoin()
    }

    /** Takes a push of [card] as the app does, to the end. */
    private suspend fun take(inbox: Inbox, card: PushCard, at: Long = ++revision) =
        coroutineScope { receive(HOST, Push(machine = HOST, revision = at, card = card), inbox, notifications, this) }

    @Test
    fun `a push with the app in front makes it read the list, and what that brings does not notify`() = inFront { inbox, server ->
        val list = list(card("a"))
        server.cards = { list }
        take(inbox, card("a"), at = list.revision!!)
        assertEquals(list.items, inbox.machines.value.single().items)
        assertTrue(showing().isEmpty())
        push(card("a", reply, merge))
        assertTrue("at its next push", showing().isEmpty())
    }

    @Test
    fun `with the app in front, a card that the newer list does not have does not notify`() = inFront { inbox, server ->
        val list = list(at = 300)
        server.cards = { list }
        take(inbox, card("a"), at = 299)
        assertTrue(showing().isEmpty())
    }

    @Test
    fun `with the app in front, a push that says nothing new reads nothing`() = inFront { inbox, server ->
        read(at = 300)
        server.cards = { throw AssertionError("read") }
        take(inbox, card("a"), at = 299)
    }

    @Test
    fun `with the app in front, a push whose read fails notifies`() = inFront { inbox, server ->
        server.cards = { throw IOException("no route") }
        take(inbox, card("a"))
        assertEquals(setOf("a"), showing().keys)
    }

    @Test
    fun `with the app in front, a card whose terminal the list could not read notifies`() = inFront { inbox, server ->
        val list = list(at = 300, unread = listOf("t1"))
        server.cards = { list }
        take(inbox, card("a"), at = 300)
        assertEquals(setOf("a"), showing().keys)
    }

    /** The state and the attempts so far of the job that catches up with [host]. */
    private fun job(host: String) = WorkManager.getInstance(context).getWorkInfosForUniqueWork("catch up with $host").get().single()

    @Test
    fun `when Firebase discards pushes, each machine's list is read, again until it answers`() {
        val hosts = listOf(HOST, "cremini.ts.net")
        Store(inboxFile).save(Saved(hosts.map { SavedMachine(it) }))
        val lists = mutableMapOf<String, ItemList?>(HOST to list(card("a")), hosts[1] to null)
        runBlocking {
            val running = Job(coroutineContext[Job])
            val pushes = object : Pushes {
                override val phone = "phone"
                override suspend fun registration() = null
                override fun listed(host: String, list: ItemList, seen: Boolean) = notifications.apply(host, list, seen)
                override fun removed(host: String) = notifications.forget(host)
            }
            val inbox = Inbox(Store(inboxFile), CoroutineScope(coroutineContext + running), io = Dispatchers.Unconfined, pushes = pushes) { host ->
                FakeServer(Outcome.Done(null)).also { it.cards = { lists[host] ?: throw IOException("no route") } }
            }
            val workers = object : WorkerFactory() {
                override fun createWorker(appContext: Context, workerClassName: String, workerParameters: WorkerParameters) =
                    CatchUpWorker(appContext, workerParameters, inbox)
            }
            WorkManagerTestInitHelper.initializeTestWorkManager(
                context,
                Configuration.Builder().setWorkerFactory(workers).setExecutor(SynchronousExecutor()).setWorkerCoroutineContext(Dispatchers.Unconfined).build(),
            )
            val driver = WorkManagerTestInitHelper.getTestDriver(context)!!
            CatchUpWorker.start(context, hosts)
            assertTrue("with no network", showing().isEmpty())
            hosts.forEach { driver.setAllConstraintsMet(job(it).id) }
            assertEquals(setOf("a"), showing().keys)
            assertEquals(WorkInfo.State.SUCCEEDED, job(HOST).state)
            assertEquals(listOf(WorkInfo.State.ENQUEUED, 1), job(hosts[1]).let { listOf(it.state, it.runAttemptCount) })

            lists[hosts[1]] = list(card("b"))
            driver.setAllConstraintsMet(job(hosts[1]).id)
            driver.setInitialDelayMet(job(hosts[1]).id)
            assertEquals(WorkInfo.State.SUCCEEDED, job(hosts[1]).state)
            assertEquals(setOf("a", "b"), showing().keys)
            inbox.remove(HOST)
            assertTrue("a removed machine", inbox.catchUp(HOST))
            running.cancelAndJoin()
        }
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
            val pushed = launch { take(inbox, card("a")) }
            asked.await()
            front.cancelAndJoin()
            withTimeout(5.seconds) { pushed.join() }
            assertEquals(setOf("a"), showing().keys)
        }
    }

    private fun keptWhenClosed(outcome: Outcome, reason: String, mayHaveArrived: Boolean = false) {
        Store(inboxFile).save(Saved(listOf(SavedMachine(HOST, ItemList(items = emptyList()), 1))))
        push(card("a"))
        val server = FakeServer(outcome)
        process(server) { _, presses -> presses.run(presses.accept(typed)) }
        assertEquals(listOf(ActRequest(card("a").id, "reply", "Drop it")), server.presses)
        assertNotNull(showing()["a"])

        gone("a")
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
