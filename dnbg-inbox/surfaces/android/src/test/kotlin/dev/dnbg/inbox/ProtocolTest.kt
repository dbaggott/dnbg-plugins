package dev.dnbg.inbox

import kotlinx.serialization.KSerializer
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class ProtocolTest {
    // Writing back what was read gives the example again, so nothing in it
    // was dropped or misread.
    @Test
    fun `every item list example is read whole`() {
        val examples = Examples.of("item-list")
        assertTrue(examples.isNotEmpty())
        for ((name, text) in examples) {
            assertEquals(name, Json.parseToJsonElement(text), wire.encodeToJsonElement(ItemList.serializer(), parseItemList(text)))
        }
    }

    @Test
    fun `every act result example is read whole`() {
        val examples = Examples.of("act-result")
        assertTrue(examples.isNotEmpty())
        for ((name, text) in examples) {
            assertEquals(name, Json.parseToJsonElement(text), wire.encodeToJsonElement(ActResult.serializer(), parseActResult(text)))
        }
    }

    @Test
    fun `a press is written as the act request examples are`() {
        val cards = Examples.list("item-list.json")
        fun check(name: String, item: Item, action: String, input: String?) = assertEquals(
            name,
            Json.parseToJsonElement(Examples.text(name)),
            wire.encodeToJsonElement(ActRequest.serializer(), actRequest(item, item.action(action), input)),
        )
        check("act-request.json", cards.item("90aecfa2"), "dismiss", null)
        check("act-request.reply.json", cards.item("old-flag"), "reply", "Drop it, and say so in the changelog")
        check("act-request.snooze.json", cards.item("blocked-b8140e27"), "snooze", "15m")
    }

    @Test
    fun `every push example is read whole`() {
        val examples = Examples.of("push")
        assertTrue(examples.isNotEmpty())
        for ((name, text) in examples) {
            assertEquals(name, Json.parseToJsonElement(text), wire.encodeToJsonElement(Push.serializer(), parsePush(text)))
        }
    }

    @Test
    fun `the registration messages are written as their examples are`() {
        fun <T> check(name: String, serializer: KSerializer<T>) {
            val json = Examples.text(name)
            assertEquals(name, Json.parseToJsonElement(json), wire.encodeToJsonElement(serializer, Json.decodeFromString(serializer, json)))
        }
        check("register-request.json", RegisterRequest.serializer())
        check("unregister-request.json", UnregisterRequest.serializer())
    }

    @Test
    fun `another version of the protocol is refused`() {
        assertThrows(SerializationException::class.java) { parsePush("""{"version": 2, "machine": "m", "revision": 1, "gone": ["t1:7:w1:a"]}""") }
        assertThrows(SerializationException::class.java) { parseItemList("""{"version": 2, "items": []}""") }
    }
}
