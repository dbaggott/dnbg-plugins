package dev.dnbg.inbox

import kotlinx.serialization.EncodeDefault
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json

// The server's messages, as dnbg-inbox/protocol/ describes them.

const val PROTOCOL_VERSION = 1

@OptIn(ExperimentalSerializationApi::class)
val wire = Json {
    ignoreUnknownKeys = true
    explicitNulls = false
}

@Serializable
data class ItemList(
    @OptIn(ExperimentalSerializationApi::class) @EncodeDefault val version: Int = PROTOCOL_VERSION,
    val items: List<Item>,
    val pressed: List<String> = emptyList(),
    /** Grows with each changed list on its machine, or null from a server that is not yet updated. */
    val revision: Long? = null,
    /** What the machine could not read in full: terminals, by address, and cards, by id. */
    val unread: List<String> = emptyList(),
)

@Serializable
data class Item(
    val id: String,
    val agent: Agent,
    val ask: Ask,
    val subject: Subject? = null,
    val actions: List<Action>,
    val source: String,
)

@Serializable
data class Agent(
    val address: String,
    val where: String,
    val title: String,
    val harness: String,
    val status: String,
)

@Serializable
data class Ask(
    val kind: String,
    val text: String,
    val options: List<String> = emptyList(),
    val command: String? = null,
)

@Serializable
data class Subject(
    val url: String,
    val kind: String? = null,
    val facts: List<Fact> = emptyList(),
)

@Serializable
data class Fact(val name: String, val value: String)

@Serializable
data class Action(
    val id: String,
    val label: String,
    val kind: String,
    val scope: String,
    val input: String? = null,
    val target: Target? = null,
)

@Serializable
data class Target(val terminal: String? = null, val url: String? = null)

@Serializable
data class ActRequest(
    val item: String,
    val action: String,
    val text: String? = null,
    @SerialName("for") val duration: String? = null,
)

@Serializable
data class ActResult(val version: Int, val result: String, val message: String? = null)

@Serializable
data class RegisterRequest(
    val phone: String,
    val token: String,
    /** In base64. */
    @SerialName("public_key") val publicKey: String,
)

@Serializable
data class UnregisterRequest(val phone: String)

/** What a push holds: one change to a machine's cards, either [card] or [gone]. */
@Serializable
data class Push(
    @OptIn(ExperimentalSerializationApi::class) @EncodeDefault val version: Int = PROTOCOL_VERSION,
    val machine: String,
    /** The revision of the list the change came from. */
    val revision: Long,
    /** A card that is new or whose buttons changed. */
    val card: PushCard? = null,
    /** The ids of cards that are gone. */
    val gone: List<String> = emptyList(),
)

/** What a card's notification shows. */
@Serializable
data class PushCard(
    val id: String,
    val title: String,
    val where: String,
    val text: String,
    val command: String? = null,
    val buttons: List<CardButton>,
)

/** One of a card's own effect actions. */
@Serializable
data class CardButton(val id: String, val label: String, val input: String? = null)

fun parsePush(json: String): Push =
    wire.decodeFromString<Push>(json).also { requireVersion(it.version) }

fun parseItemList(json: String): ItemList =
    wire.decodeFromString<ItemList>(json).also { requireVersion(it.version) }

fun parseActResult(json: String): ActResult =
    wire.decodeFromString<ActResult>(json).also { requireVersion(it.version) }

private fun requireVersion(version: Int) {
    if (version != PROTOCOL_VERSION) {
        throw SerializationException("the server speaks version $version of the inbox's protocol, and this app version $PROTOCOL_VERSION")
    }
}

/** The request for a press of [action] on [item], with what the operator typed or chose. */
fun actRequest(item: Item, action: Action, input: String?) = actRequest(item.id, action.id, action.input, input)

/** The request for a press of the action [action] on the card [item], where the action takes [takes]. */
fun actRequest(item: String, action: String, takes: String?, input: String?) = ActRequest(
    item = item,
    action = action,
    text = input.takeIf { takes == "text" },
    duration = input.takeIf { takes == "duration" },
)
