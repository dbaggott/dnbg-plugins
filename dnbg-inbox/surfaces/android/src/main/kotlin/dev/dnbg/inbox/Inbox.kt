package dev.dnbg.inbox

import java.io.IOException
import java.util.concurrent.ConcurrentHashMap
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.Serializable
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

/** Whether the app is in touch with a machine. Only the cards of a [Reachable] one can be pressed. */
sealed interface Link {
    /** No answer yet since the app came to the front. */
    data object Waiting : Link
    data object Reachable : Link
    data class Failed(val reason: String) : Link
}

/** What shows this action's input and presses: the agent for an agent action, and otherwise the card. */
fun Action.shownOn(item: Item): String = if (scope == "agent") item.agent.address else item.id

/** A press the operator made, and what came of it. */
data class Press(
    val number: Long,
    val item: Item,
    val action: Action,
    val input: String?,
    /** Null while the press runs. */
    val outcome: Outcome? = null,
    /** Whether a list has arrived that reflects the press. */
    val settled: Boolean = false,
) {
    private val ofAgent get() = action.scope == "agent"

    val shownOn: String get() = action.shownOn(item)

    fun covers(other: Item) = if (ofAgent) other.agent.address == item.agent.address else other.id == item.id
}

/** An action the operator has not got through: they typed its text and did not send it, or its press did nothing. */
@Serializable
data class Unsent(
    val number: Int,
    val agent: String,
    val action: String,
    val label: String,
    /** What the operator typed, when the action takes text. */
    val text: String? = null,
    /** Why its press did nothing, or null when it was not pressed with this text. */
    val reason: String? = null,
    /** Whether it was sent and no answer came, as [reason] says, so that the agent may have it. */
    val mayHaveArrived: Boolean = false,
    /** The card or agent it is on, as [shownOn] names it, or null once that has left the list. */
    val on: String? = null,
)

data class Machine(
    val host: String,
    /** The last list read, and when, in Unix milliseconds. */
    val list: ItemList? = null,
    val readAt: Long? = null,
    val link: Link = Link.Waiting,
    /** The last press shown on each card and agent, by [Press.shownOn]. */
    val presses: Map<String, Press> = emptyMap(),
    val unsent: List<Unsent> = emptyList(),
) {
    val items: List<Item> get() = list?.items.orEmpty()

    /** What the cards and buttons of the last list are on: each card and each agent, as [shownOn] names them. */
    private val places: Set<String> get() = items.flatMap { listOf(it.id, it.agent.address) }.toSet()

    /** What was not sent on cards that are not in the list. Each stays until the operator dismisses it. */
    val left: List<Unsent> get() = unsent.filter { it.on == null || it.on !in places }

    /** The texts not sent on the card or agent [on]. */
    fun drafts(on: String): List<Unsent> = unsent.filter { it.on == on && it.text != null }

    fun pressable(item: Item): Boolean =
        link == Link.Reachable &&
            item.id !in list?.pressed.orEmpty() &&
            presses.values.none { !it.settled && it.covers(item) }

    /**
     * The machine with [list] in place of its last one. [ended] are the
     * numbers of the presses that had ended before the list was requested:
     * one is settled once such a list no longer names its card as pressed.
     * What was not sent on a card that left stays behind.
     */
    fun read(list: ItemList, at: Long, ended: Set<Long>): Machine {
        val read = copy(list = list)
        val shown = read.places
        return read.copy(
            readAt = at,
            link = Link.Reachable,
            presses = presses
                .mapValues { (_, p) -> if (p.number in ended && p.item.id !in list.pressed) p.copy(settled = true) else p }
                .filter { (shownOn, p) -> !p.settled || shownOn in shown },
            unsent = unsent.map { if (it.on in shown) it else it.copy(on = null) },
        )
    }

    /** The machine with [press] running. Its text is no longer unsent, and what came of an earlier press on its card is past. */
    fun start(press: Press): Machine = copy(
        presses = presses + (press.shownOn to press),
        unsent = unsent.filterNot { it.on == press.shownOn && (it.action == press.action.id || it.text == null) },
    )

    fun end(press: Press, outcome: Outcome): Machine {
        val ended = copy(presses = presses.mapValues { (_, p) -> if (p.number == press.number) p.copy(outcome = outcome) else p })
        val reason = undoneText(outcome) ?: return ended
        return ended.keep(press.item, press.action, press.input.takeIf { press.action.input == "text" }, reason)
    }

    /** The machine with [text] as what the operator has typed so far for [action] on [item]. */
    fun type(item: Item, action: Action, text: String): Machine =
        if (text.isBlank()) copy(unsent = unsent.filterNot { it.isFor(item, action) && it.text != null }) else typed(item, action, text)

    // Its earlier form may have reached the agent, also once the operator has changed it.
    private fun typed(item: Item, action: Action, text: String): Machine =
        unsent.find { it.isFor(item, action) && it.mayHaveArrived }
            ?.let { lost -> copy(unsent = unsent.map { if (it == lost) lost.copy(text = text) else it }) }
            ?: keep(item, action, text, reason = null)

    /**
     * The machine with a press made on a notification kept: it did nothing for
     * [reason], or may have reached the agent, with [mayHaveArrived]. The last
     * list was read while the app was open, so it can lack the press's card,
     * and the next says whether that is still there.
     */
    fun keep(press: NotificationPress, text: String?, reason: String, mayHaveArrived: Boolean): Machine {
        val number = unsent.find { it.on == press.card && it.action == press.button.id }?.number ?: nextNumber()
        val kept = Unsent(number, press.agent, press.button.id, press.button.label, text, reason, mayHaveArrived, press.card)
        return copy(unsent = unsent.filterNot { it.number == number } + kept)
    }

    private fun nextNumber() = (unsent.maxOfOrNull { it.number } ?: 0) + 1

    private fun keep(item: Item, action: Action, text: String?, reason: String?): Machine {
        val number = unsent.find { it.isFor(item, action) }?.number ?: nextNumber()
        val kept = Unsent(number, agentTitle(item.agent), action.id, action.label, text, reason, on = action.shownOn(item))
        return copy(unsent = unsent.filterNot { it.number == number } + kept)
    }

    private fun Unsent.isFor(item: Item, of: Action) = on == of.shownOn(item) && action == of.id
}

/**
 * The machines' cards and the operator's presses. It draws nothing and decides
 * nothing about cards: the servers do.
 */
class Inbox(
    private val store: Store,
    private val scope: CoroutineScope,
    private val now: () -> Long = System::currentTimeMillis,
    private val interval: Duration = 2.seconds,
    private val io: CoroutineDispatcher = Dispatchers.IO,
    private val retry: Duration = 30.seconds,
    private val pushes: Pushes? = null,
    private val server: (host: String) -> Server,
) {
    private class Connection(val server: Server) {
        /** Holds at most one request to read the list without waiting out the interval. */
        val wake = Channel<Unit>(Channel.CONFLATED)

        /** Held for each read, so that an older list never takes the place of a newer one. */
        val reading = Mutex()

        /** Where the machine is followed, while it is. */
        @Volatile var follower: CoroutineScope? = null
    }

    private val connections = ConcurrentHashMap<String, Connection>()
    private val state: MutableStateFlow<List<Machine>>
    /** The removed machines that have yet to answer that they dropped this phone. */
    private val removed: MutableStateFlow<Set<String>>
    private val saving = Mutex()
    private var pressed = 0L

    val machines: StateFlow<List<Machine>>

    init {
        val saved = store.load()
        state = MutableStateFlow(saved.machines.map { Machine(it.host, it.list, it.readAt, unsent = it.unsent) })
        removed = MutableStateFlow(saved.removed)
        machines = state.asStateFlow()
        scope.launch {
            combine(state, removed, ::saved).distinctUntilChanged().conflate().collect { save() }
        }
    }

    private fun saved(machines: List<Machine>, removed: Set<String>) =
        Saved(machines.map { SavedMachine(it.host, it.list, it.readAt, it.unsent) }, removed)

    private suspend fun save() = saving.withLock {
        withContext(io) {
            try {
                store.save(saved(state.value, removed.value))
            } catch (_: IOException) {
                // Such as a full phone. Nothing on screen needs the file, and the next list read saves again.
            }
        }
    }

    fun add(host: String) {
        removed.update { it - host }
        state.update { all -> if (all.any { it.host == host }) all else all + Machine(host) }
    }

    fun remove(host: String) {
        // The phone registers only with a machine that has answered.
        if (pushes != null && machine(host)?.list != null) removed.update { it + host }
        state.update { all -> all.filter { it.host != host } }
        pushes?.removed(host)
    }

    /** Keeps every machine's cards up to date, each on its own, and this phone registered with each, until cancelled. */
    suspend fun follow(): Unit = coroutineScope {
        launch {
            state.map { all -> all.map { it.host } }.distinctUntilChanged().collectLatest { hosts ->
                coroutineScope {
                    for (host in hosts) {
                        launch { follow(host) }
                        launch { untilAnswered { awaitReachable(host); register(host) } }
                    }
                }
            }
        }
        if (pushes != null) {
            launch {
                removed.collectLatest { hosts ->
                    coroutineScope { hosts.forEach { launch { untilAnswered { unregister(it, pushes.phone) } } } }
                }
            }
        }
    }

    private suspend fun untilAnswered(ask: suspend () -> Unit) {
        while (true) {
            try {
                return ask()
            } catch (_: IOException) {
                delay(retry)
            }
        }
    }

    private suspend fun awaitReachable(host: String) {
        state.first { all -> all.any { it.host == host && it.link == Link.Reachable } }
    }

    private suspend fun register(host: String) {
        pushes?.registration()?.let { connection(host).server.register(it) }
    }

    private suspend fun unregister(host: String, phone: String) {
        connection(host).server.unregister(UnregisterRequest(phone))
        removed.update { it - host }
    }

    /** Registers the phone with every machine, once, as when its push token changed. */
    suspend fun register(): Unit = coroutineScope {
        for (machine in state.value) {
            launch {
                try {
                    register(machine.host)
                } catch (_: IOException) {
                    // It is registered again when the app is next opened.
                }
            }
        }
    }

    private suspend fun follow(host: String) {
        val connection = connection(host)
        try {
            coroutineScope {
                connection.follower = this
                while (true) {
                    read(host, connection)
                    withTimeoutOrNull(interval) { connection.wake.receive() }
                }
            }
        } finally {
            connection.follower = null
            change(host) { it.copy(link = Link.Waiting) }
        }
    }

    /** Whether the app is in front, showing the cards of [host]. */
    fun inFront(host: String): Boolean = connections[host]?.follower != null

    /**
     * Reads the list of [host] at once, without waiting out the interval, and
     * reports whether its cards now show: not when the read failed, nor when
     * the app is not in front or left it meanwhile.
     */
    suspend fun readNow(host: String): Boolean {
        val connection = connection(host)
        val reading = connection.follower?.async { read(host, connection) } ?: return false
        reading.join()
        return !reading.isCancelled && reading.await()
    }

    /** Reads the list of [host], and reports whether it could. */
    private suspend fun read(host: String, connection: Connection): Boolean = connection.reading.withLock {
        val ended = machine(host)?.presses?.values.orEmpty().filter { it.outcome != null }.map { it.number }.toSet()
        try {
            val list = connection.server.cards()
            change(host) { it.read(list, now(), ended) }
            listed(host, list)
            true
        } catch (e: IOException) {
            change(host) { it.copy(link = Link.Failed(e.text())) }
            false
        }
    }

    private suspend fun listed(host: String, list: ItemList) {
        if (pushes != null) withContext(io) { pushes.listed(host, list, seen = inFront(host)) }
    }

    /**
     * Reads the list of [host] for its notifications alone, with the app closed
     * too, and reports whether nothing is left to read: the machine answered,
     * or was removed.
     */
    suspend fun catchUp(host: String): Boolean {
        if (machine(host) == null) return true
        return try {
            listed(host, connection(host).server.cards())
            true
        } catch (_: IOException) {
            false
        }
    }

    /**
     * Sends a press of [action], an effect, on the card [item] of [host], once,
     * unless the card is not pressable. It runs to its end even when the app
     * leaves the front.
     */
    fun press(host: String, item: Item, action: Action, input: String? = null) {
        if (machine(host)?.pressable(item) != true) return
        val press = Press(++pressed, item, action, input)
        change(host) { it.start(press) }
        val connection = connection(host)
        scope.launch {
            val outcome = connection.server.press(actRequest(item, action, input))
            change(host) { it.end(press, outcome) }
            connection.wake.trySend(Unit)
        }
    }

    /**
     * Sends a press made on a notification, once. The app may be closed, so
     * unlike [press] it does not ask whether the card is pressable: the server
     * says what came of it.
     */
    suspend fun send(press: NotificationPress): Outcome {
        val connection = connection(press.host)
        val outcome = connection.server.press(actRequest(press.card, press.button.id, press.button.input, press.input))
        connection.wake.trySend(Unit)
        return outcome
    }

    /**
     * Keeps a press made on a notification that did nothing, as [press] does,
     * and the text of one whose answer was lost, which is nowhere else. It is
     * saved when this returns, since Android may end the app then.
     */
    suspend fun keep(press: NotificationPress, outcome: Outcome) {
        val text = press.input.takeIf { press.button.input == "text" }
        val lost = (outcome as? Outcome.Lost)?.takeIf { text != null }
        val reason = undoneText(outcome)
            ?: lost?.let { "no answer (${it.reason}), so it may already have reached the agent" }
            ?: return
        change(press.host) { it.keep(press, text, reason, mayHaveArrived = lost != null) }
        save()
    }

    /** Keeps what the operator has typed so far for [action] on [item], which a press of it takes. */
    fun draft(host: String, item: Item, action: Action, text: String) {
        change(host) { it.type(item, action, text) }
    }

    fun dismiss(host: String, unsent: Unsent) {
        change(host) { it.copy(unsent = it.unsent - unsent) }
    }

    private fun machine(host: String) = state.value.find { it.host == host }

    private fun connection(host: String) = connections.computeIfAbsent(host) { Connection(server(host)) }

    private fun change(host: String, to: (Machine) -> Machine) {
        state.update { all -> all.map { if (it.host == host) to(it) else it } }
    }
}

/** The host in what the operator typed or pasted, such as `https://mac.tail1234.ts.net:8738/`, or null when it has none. */
fun hostOf(typed: String): String? =
    "https://${typed.trim().substringAfter("://")}".toHttpUrlOrNull()?.host?.trimEnd('.')?.ifEmpty { null }
