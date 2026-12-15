package dev.dnbg.inbox

import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import mockwebserver3.MockResponse
import mockwebserver3.MockWebServer
import mockwebserver3.SocketEffect
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class ServerTest {
    private val web = MockWebServer().also { it.start() }

    private val server by lazy { HttpServer(web.url("/")) }
    private val request = ActRequest("t1:2:w3:k", "reply", text = "yes")

    @After
    fun close() = web.close()

    private fun answer(code: Int, body: String) = MockResponse.Builder().code(code).body(body).build()

    @Test
    fun `the cards are asked for with the app's header`() = runBlocking {
        web.enqueue(answer(200, Examples.text("item-list.json")))
        assertEquals(Examples.list("item-list.json"), server.cards())
        val sent = web.takeRequest()
        assertEquals("GET /v1/cards", "${sent.method} ${sent.url.encodedPath}")
        assertTrue(sent.headers["Dnbg-Inbox-Client"] != null)
    }

    @Test
    fun `a press is sent as JSON with the app's header`() = runBlocking {
        web.enqueue(answer(200, Examples.text("act-result.json")))
        assertEquals(Outcome.Done(null), server.press(request))
        val sent = web.takeRequest()
        assertEquals("POST /v1/act", "${sent.method} ${sent.url.encodedPath}")
        assertTrue(sent.headers["Dnbg-Inbox-Client"] != null)
        assertTrue(sent.headers["Content-Type"]!!.startsWith("application/json"))
        assertEquals(Json.parseToJsonElement("""{"item": "t1:2:w3:k", "action": "reply", "text": "yes"}"""), Json.parseToJsonElement(sent.body!!.utf8()))
    }

    @Test
    fun `each act result is its outcome`() = runBlocking {
        web.enqueue(answer(200, Examples.text("act-result.stale.json")))
        assertEquals(Outcome.Stale, server.press(request))
        web.enqueue(answer(500, Examples.text("act-result.error.json")))
        assertEquals(Outcome.Failed("reply needs --text"), server.press(request))
    }

    @Test
    fun `a list that can't be read says why`() {
        fun reason(response: MockResponse): String? {
            web.enqueue(response)
            return assertThrows(IOException::class.java) { runBlocking { server.cards() } }.message
        }
        assertEquals("refused: not the operator's Tailscale login", reason(answer(403, """{"version":1,"result":"error","message":"refused: not the operator's Tailscale login"}""")))
        assertEquals("HTTP 502", reason(answer(502, "")))
        assertTrue(reason(answer(200, "<html>"))!!.startsWith("Unreadable answer"))
    }

    // OkHttp would repeat the request after each of these by itself.
    @Test
    fun `a press whose answer is lost is sent exactly once`() = runBlocking {
        val losses = listOf(
            MockResponse.Builder().onRequestBody(SocketEffect.CloseSocket()).build(),
            MockResponse.Builder().onResponseStart(SocketEffect.CloseSocket()).build(),
            MockResponse.Builder().code(503).addHeader("Retry-After", "0").build(),
            MockResponse.Builder().code(408).build(),
            MockResponse.Builder().code(307).addHeader("Location", "/v1/act").build(),
        )
        for ((i, loss) in losses.withIndex()) {
            web.enqueue(loss)
            // What a second request would get.
            web.enqueue(answer(200, Examples.text("act-result.json")))
            val outcome = server.press(request)
            assertTrue("$i: $outcome", outcome is Outcome.Lost)
            assertTrue("$i", web.takeRequest(1, TimeUnit.SECONDS) != null)
            assertNull("$i", web.takeRequest(200, TimeUnit.MILLISECONDS))
            // Takes the answer no request took.
            server.cardsOrNull()
            web.takeRequest(1, TimeUnit.SECONDS)
        }
    }

    private suspend fun Server.cardsOrNull() = try {
        cards()
    } catch (_: IOException) {
        null
    }

    @Test
    fun `a press answered after 30 seconds is not lost`() = runBlocking {
        web.enqueue(MockResponse.Builder().body(Examples.text("act-result.json")).headersDelay(30, TimeUnit.SECONDS).build())
        assertEquals(Outcome.Done(null), server.press(request))
    }
}
