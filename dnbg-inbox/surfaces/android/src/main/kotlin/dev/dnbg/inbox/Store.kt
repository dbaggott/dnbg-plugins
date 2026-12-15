package dev.dnbg.inbox

import java.io.File
import java.nio.file.Files
import java.nio.file.StandardCopyOption.ATOMIC_MOVE
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException

/** What outlives the app: the machines, each with its last cards and when they were read. */
data class Saved(val machines: List<SavedMachine> = emptyList())

data class SavedMachine(val host: String, val list: ItemList? = null, val readAt: Long? = null)

class Store(private val file: File) {
    /**
     * The file's form. [StoredMachine.cards] is the list's JSON as a string, so
     * that the machines can still be read after the protocol changed.
     */
    @Serializable
    private data class Stored(val machines: List<StoredMachine>)

    @Serializable
    private data class StoredMachine(val host: String, val cards: String? = null, val readAt: Long? = null)

    /** What was saved, without the cards an earlier version of the app wrote that this one can't read. */
    fun load(): Saved {
        if (!file.exists()) return Saved()
        return Saved(
            wire.decodeFromString(Stored.serializer(), file.readText()).machines.map { (host, cards, readAt) ->
                val list = try {
                    cards?.let(::parseItemList)
                } catch (_: SerializationException) {
                    null
                }
                SavedMachine(host, list, readAt.takeIf { list != null })
            },
        )
    }

    /** Replaces the file whole, so that it is never half written. */
    fun save(saved: Saved) {
        val stored = Stored(saved.machines.map { StoredMachine(it.host, it.list?.let { list -> wire.encodeToString(ItemList.serializer(), list) }, it.readAt) })
        val next = File(file.path + ".next")
        next.outputStream().use {
            it.write(wire.encodeToString(Stored.serializer(), stored).encodeToByteArray())
            it.fd.sync()
        }
        Files.move(next.toPath(), file.toPath(), ATOMIC_MOVE)
    }
}
