package dev.dnbg.inbox

import java.io.File
import java.nio.file.Files
import java.nio.file.StandardCopyOption.ATOMIC_MOVE
import kotlinx.serialization.Serializable

/** What outlives the app: the machines, each with its last cards and when they were read. */
@Serializable
data class Saved(val machines: List<SavedMachine> = emptyList())

@Serializable
data class SavedMachine(val host: String, val list: ItemList? = null, val readAt: Long? = null)

class Store(private val file: File) {
    fun load(): Saved =
        if (file.exists()) wire.decodeFromString(Saved.serializer(), file.readText()) else Saved()

    /** Replaces the file whole, so that it is never half written. */
    fun save(saved: Saved) {
        val next = File(file.path + ".next")
        next.outputStream().use {
            it.write(wire.encodeToString(Saved.serializer(), saved).encodeToByteArray())
            it.fd.sync()
        }
        Files.move(next.toPath(), file.toPath(), ATOMIC_MOVE)
    }
}
