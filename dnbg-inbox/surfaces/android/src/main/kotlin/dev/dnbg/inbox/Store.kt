package dev.dnbg.inbox

import java.io.File
import java.nio.file.Files
import java.nio.file.StandardCopyOption.ATOMIC_MOVE
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException

/**
 * What outlives the app: the machines, each with its last cards and what the
 * operator did not get through, and the hosts of the removed ones that have yet
 * to be told.
 */
data class Saved(val machines: List<SavedMachine> = emptyList(), val removed: Set<String> = emptySet())

data class SavedMachine(
    val host: String,
    val list: ItemList? = null,
    val readAt: Long? = null,
    val unsent: List<Unsent> = emptyList(),
)

class Store(private val file: File) {
    /**
     * The file's form. [StoredMachine.cards] is the list's JSON as a string, so
     * that the machines can still be read after the protocol changed.
     */
    @Serializable
    private data class Stored(val machines: List<StoredMachine>, val removed: Set<String> = emptySet())

    @Serializable
    private data class StoredMachine(
        val host: String,
        val cards: String? = null,
        val readAt: Long? = null,
        val unsent: List<Unsent> = emptyList(),
    )

    /** What was saved, without the cards an earlier version of the app wrote that this one can't read. */
    fun load(): Saved {
        if (!file.exists()) return Saved()
        val stored = wire.decodeFromString(Stored.serializer(), file.readText())
        return Saved(
            stored.machines.map { (host, cards, readAt, unsent) ->
                val list = try {
                    cards?.let(::parseItemList)
                } catch (_: SerializationException) {
                    null
                }
                SavedMachine(host, list, readAt.takeIf { list != null }, unsent)
            },
            stored.removed,
        )
    }

    fun save(saved: Saved) {
        val stored = Stored(
            saved.machines.map { (host, list, readAt, unsent) ->
                StoredMachine(host, list?.let { wire.encodeToString(ItemList.serializer(), it) }, readAt, unsent)
            },
            saved.removed,
        )
        file.replace(wire.encodeToString(Stored.serializer(), stored))
    }
}

/** Replaces the file whole with [text], so that it is never half written. */
fun File.replace(text: String) {
    val next = File("$path.next")
    next.outputStream().use {
        it.write(text.encodeToByteArray())
        it.fd.sync()
    }
    Files.move(next.toPath(), toPath(), ATOMIC_MOVE)
}
