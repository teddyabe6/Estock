package et.suqe.bank_messages

import java.io.File
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread
import org.json.JSONArray
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** From a message that came to the server knowing of it, over a real connection. */
class PassOnTest {

    private class Asked(val line: String, val headers: Map<String, String>, val body: JSONObject)

    /** A server that answers as [answer] says, and remembers what it was asked. */
    private class Server(var answer: (Asked) -> Pair<Int, JSONObject>) {
        private val socket = ServerSocket(0)
        val asked = CopyOnWriteArrayList<Asked>()
        val address = "http://127.0.0.1:${socket.localPort}/api/v1"

        init {
            thread(isDaemon = true) {
                while (!socket.isClosed) {
                    val client = try {
                        socket.accept()
                    } catch (_: java.io.IOException) {
                        break
                    }
                    client.use(::serve)
                }
            }
        }

        private fun serve(client: Socket) {
            val input = client.getInputStream()
            fun line(): String {
                val out = StringBuilder()
                while (true) {
                    val char = input.read()
                    if (char < 0 || char == '\n'.code) return out.toString().trimEnd('\r')
                    out.append(char.toChar())
                }
            }
            val first = line()
            val headers = generateSequence(::line).takeWhile { it.isNotEmpty() }
                .associate { it.substringBefore(':').lowercase() to it.substringAfter(':').trim() }
            val body = ByteArray(headers["content-length"]?.toInt() ?: 0)
            var got = 0
            while (got < body.size) got += input.read(body, got, body.size - got)
            val one = Asked(first, headers, JSONObject(body.toString(Charsets.UTF_8).ifEmpty { "{}" }))
            asked += one
            val (status, said) = answer(one)
            val bytes = said.toString().toByteArray()
            client.getOutputStream().apply {
                write("HTTP/1.1 $status Said\r\nContent-Length: ${bytes.size}\r\nConnection: close\r\n\r\n".toByteArray())
                write(bytes)
                flush()
            }
        }

        fun close() = socket.close()
    }

    private val rules = JSONObject(shared("bank_messages.json"))
    private val file = File.createTempFile("box", ".json", folder())
    private val box = Box(file)
    private var now = 1_800_000_000_000L
    private val server = Server { asked -> 200 to fine(asked) }

    private fun fine(asked: Asked) = JSONObject()
        .put("new", asked.body.optJSONArray("arrivals")?.length() ?: 0)
        .put("rules_version", rules.getInt("version"))
        .put("banks", JSONArray(Box.keys(rules)))

    private fun came(amount: String, number: String, at: Long = now, sender: String = "127") = Message(
        sender,
        "Dear Hana \nYou have received ETB $amount from Dawit Tesfaye(2519****0017)  on 27/12/2026 10:20:30. " +
            "Your transaction number is $number. Your current E-Money Account  balance is ETB 142,306.95.",
        at,
        at - 2_000,
    )

    private fun pass(evenIfNothing: Boolean = false) = PassOn(box) { now }.run(evenIfNothing)

    private fun arrivals(asked: Asked) =
        asked.body.getJSONArray("arrivals").let { list -> (0 until list.length()).map { list.getJSONObject(it) } }

    @Before
    fun turnOn() {
        file.delete()
        box.start(server.address, "the-key", "phone-1", "shop-1", rules, now)
        box.open { it.put(Box.APP, "0.4.0+16") }
    }

    @After
    fun close() {
        server.close()
        file.delete()
    }

    @Test
    fun moneyThatCameInIsToldAndNeverTheBalance() {
        assertTrue(box.take(listOf(came("1,250.00", "DAB1C2D3E4")), now))
        assertTrue(pass())

        val asked = server.asked.single()
        assertEquals("POST /api/v1/payment-check/phone/arrivals HTTP/1.1", asked.line)
        assertEquals("the-key", asked.headers["x-phone-key"])
        assertEquals("0.4.0+16", asked.headers["x-app-version"])
        assertEquals("owner", asked.headers["x-app-edition"])
        assertEquals("2027-01-15T08:00:00.000Z", asked.body.getString("phone_clock"))
        val told = arrivals(asked).single()
        assertEquals(
            setOf("bank", "amount", "payer_name", "payer_number", "reference", "received_at", "sent_at", "fingerprint"),
            told.keys().asSequence().toSet(),
        )
        assertEquals("telebirr", told.getString("bank"))
        assertEquals("1250.00", told.getString("amount"))
        assertEquals("Dawit Tesfaye", told.getString("payer_name"))
        assertEquals("0017", told.getString("payer_number"))
        assertEquals("DAB1C2D3E4", told.getString("reference"))
        assertEquals("2027-01-15T07:59:58.000Z", told.getString("sent_at"))
        // The balance as it is written, or as a number. A shorter piece of it is in some
        // fingerprints and secrets by chance.
        for (private in listOf("142,306", "142306", "306.95", "Hana", "Dear")) {
            assertFalse(private, asked.body.toString().contains(private))
            assertFalse("$private is kept", file.readText().contains(private))
        }
        // Told once.
        assertTrue(pass())
        assertEquals(1, server.asked.size)
    }

    @Test
    fun theSameMessageAgainIsTheSameMoney() {
        assertTrue(box.take(listOf(came("500", "DAB1C2D3E4")), now))
        // From the inbox now, with other spaces and another time.
        val again = came("500", "DAB1C2D3E4", now + 900)
        assertFalse(box.take(listOf(Message(again.sender, again.text.replace(" \n", "\r\n"), again.receivedAt, null)), now))
        assertTrue(box.take(listOf(came("500", "DAB1C2D3E5")), now))
        assertTrue(pass())
        assertEquals(2, arrivals(server.asked.single()).size)
    }

    @Test
    fun nothingFromBeforeItWasTurnedOnOrFromAnybodyElse() {
        assertFalse(box.take(listOf(came("500", "DAB1C2D3E4", now - 1)), now))
        assertFalse(box.take(listOf(came("500", "DAB1C2D3E4", sender = "0911223344")), now))
        assertTrue(pass())
        assertEquals(0, server.asked.size)
        assertFalse(file.readText().contains("Dawit"))
    }

    @Test
    fun withoutAConnectionItWaitsAndGoesLater() {
        server.close()
        box.take(listOf(came("500", "DAB1C2D3E4")), now)
        assertFalse(pass())
        assertEquals("offline", box.open { it.getString("trouble") })
        assertEquals(1, box.open { it.getJSONArray("waiting").length() })

        val back = Server { 200 to fine(it) }
        box.open { it.put(Box.SERVER, back.address) }
        assertTrue(pass())
        assertEquals(1, arrivals(back.asked.single()).size)
        assertFalse(box.open { it.has("trouble") })
        back.close()
    }

    @Test
    fun aServerInTroubleIsTriedAgainAndAnAppTooOldKeepsWhatItHas() {
        box.take(listOf(came("500", "DAB1C2D3E4")), now)
        server.answer = { 502 to JSONObject() }
        assertFalse(pass())
        server.answer = { 426 to JSONObject() }
        assertTrue(pass())
        assertEquals("update", box.open { it.getString("trouble") })
        assertEquals(1, box.open { it.getJSONArray("waiting").length() })
    }

    @Test
    fun stoppedFromTheOwnersAccountItKeepsNothing() {
        box.take(listOf(came("500", "DAB1C2D3E4")), now)
        server.answer = { 401 to JSONObject().put("code", "phone_stopped") }
        assertTrue(pass())
        assertFalse(box.isOn)
        assertEquals("""{"trouble":"stopped"}""", file.readText())
        // And reads no more.
        assertFalse(box.take(listOf(came("700", "DAB1C2D3E5")), now))
    }

    @Test
    fun oneTheServerCannotTakeDoesNotHoldUpTheOthers() {
        val messages = (1..5).map { came("${it}00", "DAB1C2D3E$it") }
        box.take(messages, now)
        server.answer = { asked ->
            if (arrivals(asked).any { it.getString("amount") == "300.00" }) 422 to JSONObject() else 200 to fine(asked)
        }
        assertTrue(pass())
        val taken = server.asked.filter { asked -> arrivals(asked).none { it.getString("amount") == "300.00" } }
            .flatMap { arrivals(it) }.map { it.getString("amount") }
        assertEquals(listOf("100.00", "200.00", "400.00", "500.00"), taken.sorted())
        assertEquals(0, box.open { it.getJSONArray("waiting").length() })
    }

    @Test
    fun anHourlyWordBringsNewWordingAndTheBanksChosenSince() {
        val newer = JSONObject(rules.toString()).put("version", rules.getInt("version") + 1)
        newer.put("banks", JSONArray().put(rules.getJSONArray("banks").getJSONObject(1)))
        server.answer = { asked ->
            when {
                asked.line.startsWith("GET /api/v1/payment-check/phone/rules") -> 200 to newer
                else -> 200 to fine(asked).put("rules_version", newer.getInt("version")).put("banks", JSONArray(listOf("cbe")))
            }
        }
        now += TimeUnit.HOURS.toMillis(1)
        assertTrue(pass(evenIfNothing = true))
        assertEquals(0, arrivals(server.asked.first()).size)
        assertEquals(listOf("cbe"), box.open { Box.keys(it.getJSONObject("rules")) })
        assertEquals(now, box.open { it.getLong("told_at") })
        assertFalse("telebirr is not read any more", box.take(listOf(came("500", "DAB1C2D3E4")), now))
        // Asked no more than once while nothing changes.
        assertTrue(pass(evenIfNothing = true))
        assertEquals(3, server.asked.size)
    }

    @Test
    fun aBankChosenLaterIsReadFromThen() {
        val both = rules
        val one = JSONObject(rules.toString()).put("banks", JSONArray().put(rules.getJSONArray("banks").getJSONObject(1)))
        box.start(server.address, "k", "p", "s", one, now)
        now += 60_000
        box.open { box.putRules(it, both, now) }
        assertFalse(box.take(listOf(came("500", "DAB1C2D3E4", now - 1)), now))
        assertTrue(box.take(listOf(came("500", "DAB1C2D3E5", now)), now))
    }

    @Test
    fun turnedOffOnThePhoneTheServerHearsOfIt() {
        PassOn(box) { now }.stop()
        assertEquals("DELETE /api/v1/payment-check/phone HTTP/1.1", server.asked.single().line)
        assertEquals("the-key", server.asked.single().headers["x-phone-key"])
        assertEquals("{}", file.readText())
    }

    @Test
    fun whatCouldNotBeReadIsKeptHidden() {
        val strange = "Dear Hana, your account has got ETB 1,250.00 credit from Dawit. Balance is ETB 98,765.43"
        assertFalse(box.take(listOf(Message("CBE", strange, now, null)), now))
        val unread = box.open { it.getJSONArray("unread").getJSONObject(0) }
        assertEquals("cbe", unread.getString("bank"))
        assertEquals("Dear xxxx, your account has xxx ETB 0,000.00 credit from xxxxx.", unread.getString("text"))
        assertTrue(pass())
        assertEquals("It is not sent", 0, server.asked.size)
    }

    @Test
    fun newWordingReadsWhatCouldNotBeReadBefore() {
        val strange = Message("CBE", "Dear Hana, your account has got ETB 1,250.00 credit from Dawit.", now, null)
        box.take(listOf(strange), now)
        val came = now
        now += TimeUnit.HOURS.toMillis(5)
        box.open { it.put(Box.LOOKED_UNTIL, now) }
        assertFalse("It has been looked at", box.take(listOf(strange), now))

        val newer = JSONObject(rules.toString()).put("version", rules.getInt("version") + 1)
        newer.getJSONObject("common").getJSONArray("money_in").put("has got ETB ([0-9,.]+) credit")
        box.open { box.putRules(it, newer, now) }
        assertEquals("The inbox is looked through from there again", came, box.open { it.getLong(Box.LOOKED_UNTIL) })
        assertTrue(box.take(listOf(strange), now))
        assertEquals("1250.00", box.open { it.getJSONArray(Box.WAITING).getJSONObject(0).getString("amount") })
        assertEquals(0, box.open { it.getJSONArray(Box.UNREAD).length() })
        // The same wording again changes nothing.
        box.open { box.putRules(it, newer, now) }
        assertFalse(box.take(listOf(strange), now))
    }

    @Test
    fun eachPhonesFingerprintsAreItsOwn() {
        fun print() = box.open { it.getJSONArray("waiting").getJSONObject(0).getString("fingerprint") }
        box.take(listOf(came("500", "DAB1C2D3E4")), now)
        val first = print()
        box.start(server.address, "k", "p", "s", rules, now)
        box.take(listOf(came("500", "DAB1C2D3E4")), now)
        assertNotEquals(first, print())
        assertTrue(Regex("[0-9a-f]{64}").matches(first))
    }
}
