package dev.dnbg.inbox

import android.text.format.DateUtils
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp

typealias OnPress = (host: String, item: Item, action: Action, input: String?) -> Unit

@Composable
fun InboxTheme(content: @Composable () -> Unit) {
    val context = LocalContext.current
    MaterialTheme(
        colorScheme = if (isSystemInDarkTheme()) dynamicDarkColorScheme(context) else dynamicLightColorScheme(context),
        content = content,
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun InboxScreen(
    machines: List<Machine>,
    onAdd: (host: String) -> Unit,
    onRemove: (host: String) -> Unit,
    onPress: OnPress,
) {
    var editing by rememberSaveable { mutableStateOf(false) }
    val showMachines = editing || machines.isEmpty()
    val groups = queue(machines)
    BackHandler(enabled = editing) { editing = false }
    Scaffold(
        topBar = {
            TopAppBar(
                title = {
                    val count = groups.sumOf { it.cards.size }
                    Text(if (showMachines) "Machines" else if (count > 0) "Inbox ($count)" else "Inbox")
                },
                actions = {
                    if (machines.isNotEmpty()) {
                        TextButton(onClick = { editing = !editing }) { Text(if (editing) "Done" else "Machines") }
                    }
                },
            )
        },
    ) { insets ->
        Box(Modifier.padding(insets).imePadding().fillMaxSize()) {
            if (showMachines) MachineList(machines, onAdd, onRemove) else Queue(machines, groups, onPress)
        }
    }
}

@Composable
private fun MachineList(machines: List<Machine>, onAdd: (String) -> Unit, onRemove: (String) -> Unit) {
    var typed by rememberSaveable { mutableStateOf("") }
    val host = hostOf(typed)
    val add = {
        if (host != null) {
            onAdd(host)
            typed = ""
        }
    }
    LazyColumn(contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        items(machines, key = { it.host }) { machine ->
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(machine.host)
                    Muted(linkText(machine) ?: "Connected")
                }
                TextButton(onClick = { onRemove(machine.host) }) { Text("Remove") }
            }
        }
        item {
            OutlinedTextField(
                value = typed,
                onValueChange = { typed = it },
                modifier = Modifier.fillMaxWidth(),
                singleLine = true,
                label = { Text("Machine's Tailscale name") },
                placeholder = { Text("mac.tail1234.ts.net") },
                supportingText = { Text("Its full name, from the Tailscale app. The machine must run the inbox server.") },
                keyboardOptions = KeyboardOptions(
                    capitalization = KeyboardCapitalization.None,
                    autoCorrectEnabled = false,
                    keyboardType = KeyboardType.Uri,
                    imeAction = ImeAction.Done,
                ),
                keyboardActions = KeyboardActions(onDone = { add() }),
            )
        }
        item { Button(onClick = add, enabled = host != null) { Text("Add") } }
    }
}

@Composable
private fun Queue(machines: List<Machine>, groups: List<Group>, onPress: OnPress) {
    LazyColumn(
        Modifier.fillMaxSize(),
        contentPadding = PaddingValues(horizontal = 12.dp, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        items(machines.filter { it.link != Link.Reachable }, key = { "machine ${it.host}" }) { machine ->
            val failed = machine.link is Link.Failed
            Text(
                "${machineName(machine.host)}: ${linkText(machine)}",
                style = MaterialTheme.typography.bodySmall,
                color = if (failed) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        if (groups.isEmpty() && machines.all { it.link == Link.Reachable }) {
            item {
                Box(Modifier.fillParentMaxSize(), contentAlignment = Alignment.Center) { Muted("Nothing needs you") }
            }
        }
        for (group in groups) {
            val machine = machines.first { it.host == group.key.host }
            item(key = "agent ${group.key}") { GroupHeader(group, machine, onPress) }
            items(group.cards, key = { "card ${it.key}" }) { ItemCard(it, group, onPress) }
        }
    }
}

/** An agent: its status, title and place, with its own buttons. */
@Composable
private fun GroupHeader(group: Group, machine: Machine, onPress: OnPress) {
    Column(Modifier.padding(top = 12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Box(Modifier.size(8.dp).background(statusColor(group.agent.status), CircleShape))
            Column(Modifier.weight(1f)) {
                Text(agentTitle(group.agent), style = MaterialTheme.typography.titleMedium)
                Muted(placeLine(group.key.host, group.agent))
                if (machine.link != Link.Reachable && machine.readAt != null) Muted("As of ${timeText(machine.readAt)}")
            }
        }
        Actions(group.key.host, group.agent, group.actionItem, group.actions, group.enabled, group.press, onPress)
    }
}

/**
 * A card: a stripe in the color of how much it needs; its subject's title, when
 * it has one, over the subject's reference, which opens it; the ask, with
 * Snooze and Dismiss in the corner; the subject's other facts; the buttons.
 */
@Composable
private fun ItemCard(card: Card, group: Group, onPress: OnPress) {
    val item = card.item
    val host = card.key.host
    val context = LocalContext.current
    val facts = item.subject?.facts.orEmpty()
    val title = facts.find { it.name == "title" }
    val open = openAction(card.actions)
    Card(Modifier.fillMaxWidth()) {
        Row(Modifier.height(IntrinsicSize.Min)) {
            Box(Modifier.width(4.dp).fillMaxHeight().background(kindColor(item.ask.kind)))
            Column(Modifier.weight(1f).padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                if (title != null) Text(title.value, style = MaterialTheme.typography.titleMedium, color = MaterialTheme.colorScheme.onSurface)
                if (item.subject != null) {
                    val target = open?.target
                    Text(
                        subjectLine(item.subject),
                        Modifier.clickable(enabled = card.enabled && target != null, onClickLabel = open?.label) {
                            if (target != null) navigate(context, host, item.agent, target)
                        }.fillMaxWidth().padding(vertical = 4.dp),
                        style = MaterialTheme.typography.bodySmall,
                        color = if (card.enabled && target != null) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                SelectionContainer { Text(item.ask.text, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurface) }
                if (item.ask.options.isNotEmpty()) {
                    Column { item.ask.options.forEachIndexed { i, option -> Muted("${i + 1}. $option") } }
                }
                if (item.ask.command != null) {
                    Inset { SelectionContainer { Text(item.ask.command, style = MaterialTheme.typography.bodySmall, fontFamily = FontFamily.Monospace) } }
                }
                val shown = facts.filter { it != title && it.name != "closes" }
                if (shown.isNotEmpty()) {
                    Inset {
                        shown.forEach { fact ->
                            Row {
                                Text(fact.name, Modifier.width(88.dp), style = MaterialTheme.typography.bodySmall, fontWeight = FontWeight.Medium)
                                Text(subjectRef(fact.value), Modifier.weight(1f), style = MaterialTheme.typography.bodySmall)
                            }
                        }
                    }
                }
                Actions(host, item.agent, item, card.actions.filter { it != open }, card.enabled, card.press, onPress)
            }
        }
    }
}

// How long a snooze can be, in Go's duration syntax, and in words.
private val SNOOZES = listOf("15m" to "15 min", "1h" to "1 hour", "4h" to "4 hours")

/**
 * The buttons of a card or an agent, then the input the pressed one asks for,
 * then what the last press came to.
 */
@Composable
private fun Actions(
    host: String,
    agent: Agent,
    item: Item,
    actions: List<Action>,
    enabled: Boolean,
    press: Press?,
    onPress: OnPress,
) {
    val context = LocalContext.current
    var askingId by rememberSaveable { mutableStateOf<String?>(null) }
    val asking = actions.find { it.id == askingId }
    val run = { action: Action ->
        when {
            action.target != null -> navigate(context, host, agent, action.target)
            action.input != null -> askingId = action.id
            else -> onPress(host, item, action, null)
        }
    }
    val send = { input: String ->
        if (asking != null) onPress(host, item, asking, input)
        askingId = null
    }
    Column {
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            for (action in actions) {
                val onClick = { run(action) }
                when (actionWeight(action)) {
                    Weight.PRIMARY -> Button(onClick, enabled = enabled) { Text(action.label) }
                    Weight.PLAIN -> FilledTonalButton(onClick, enabled = enabled) { Text(action.label) }
                    Weight.QUIET -> IconButton(onClick, enabled = enabled) {
                        Icon(painterResource(if (action.id == "dismiss") R.drawable.dismiss else R.drawable.snooze), action.label)
                    }
                }
            }
        }
        when (asking?.input) {
            // What was typed comes back when its press did not get through.
            "text" -> TextInput(
                initial = press?.takeIf { it.action.id == asking.id && it.outcome !is Outcome.Done }?.input.orEmpty(),
                label = asking.label,
                enabled = enabled,
                onSend = send,
                onCancel = { askingId = null },
            )
            "duration" -> FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), itemVerticalAlignment = Alignment.CenterVertically) {
                Muted("${asking.label} for")
                SNOOZES.forEach { (length, words) -> FilledTonalButton({ send(length) }, enabled = enabled) { Text(words) } }
                TextButton({ askingId = null }) { Text("Cancel") }
            }
        }
        if (press != null) PressText(press)
    }
}

@Composable
private fun TextInput(initial: String, label: String, enabled: Boolean, onSend: (String) -> Unit, onCancel: () -> Unit) {
    var text by rememberSaveable { mutableStateOf(initial) }
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { focus.requestFocus() }
    OutlinedTextField(
        value = text,
        onValueChange = { text = it },
        modifier = Modifier.fillMaxWidth().focusRequester(focus),
        label = { Text(label) },
        maxLines = 8,
        keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
    )
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Button({ onSend(text) }, enabled = enabled && text.isNotBlank()) { Text("Send") }
        TextButton(onCancel) { Text("Cancel") }
    }
}

@Composable
private fun PressText(press: Press) {
    val label = press.action.label
    val (text, good) = when (val outcome = press.outcome) {
        null -> "$label: running…" to true
        is Outcome.Done -> (outcome.message ?: "$label: done") to true
        Outcome.Stale -> "$label: nothing was done, because the card had changed" to false
        is Outcome.Failed -> outcome.message to false
        is Outcome.Lost -> "$label: no answer (${outcome.reason}). " +
            (if (press.settled) "The card is still here, so check before you press again." else "Checking whether it ran…") to false
    }
    Text(
        text,
        Modifier.padding(top = 4.dp),
        style = MaterialTheme.typography.bodySmall,
        color = if (good) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.error,
    )
}

@Composable
private fun Muted(text: String) =
    Text(text, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)

@Composable
private fun Inset(content: @Composable ColumnScope.() -> Unit) =
    Surface(Modifier.fillMaxWidth(), shape = MaterialTheme.shapes.small, color = MaterialTheme.colorScheme.surface) {
        Column(Modifier.padding(8.dp), verticalArrangement = Arrangement.spacedBy(4.dp), content = content)
    }

/** Why a machine's cards are not current, with when they were read, or null when they are. */
@Composable
private fun linkText(machine: Machine): String? {
    val read = machine.readAt?.let { "last read ${timeText(it)}" }
    return when (val link = machine.link) {
        Link.Reachable -> null
        Link.Waiting -> listOfNotNull("connecting…", read).joinToString(" · ")
        is Link.Failed -> listOfNotNull(link.reason, read).joinToString(" · ")
    }
}

@Composable
private fun timeText(at: Long): String {
    val date = if (DateUtils.isToday(at)) 0 else DateUtils.FORMAT_SHOW_DATE or DateUtils.FORMAT_ABBREV_MONTH
    return DateUtils.formatDateTime(LocalContext.current, at, DateUtils.FORMAT_SHOW_TIME or date)
}

// An agent blocked or failed is stuck; an ask its workflow wrote is the
// accent; one that stopped without declaring anything recedes.
@Composable
private fun kindColor(kind: String): Color = when (kind) {
    "blocked", "error" -> MaterialTheme.colorScheme.error
    "stopped" -> MaterialTheme.colorScheme.outline
    else -> MaterialTheme.colorScheme.primary
}

@Composable
private fun statusColor(status: String): Color = when (status) {
    "blocked", "error" -> MaterialTheme.colorScheme.error
    "working" -> MaterialTheme.colorScheme.tertiary
    "done" -> MaterialTheme.colorScheme.primary
    else -> MaterialTheme.colorScheme.outline
}
