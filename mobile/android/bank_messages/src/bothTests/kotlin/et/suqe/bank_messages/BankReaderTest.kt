package et.suqe.bank_messages

import java.util.regex.Pattern
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * The phone reads every message in the server's own list as the server does. These run on a computer
 * and on a phone, which does not read patterns and JSON in quite the same way.
 */
class BankReaderTest {
    private val rules = JSONObject(shared("bank_messages.json"))
    private val reader = BankReader(rules)

    private fun said(reading: Reading) = listOf(
        reading.result,
        reading.bank,
        reading.amount?.toPlainString(),
        reading.payer,
        reading.payerNumber,
        reading.reference,
    )

    @Test
    fun everyMessageIsReadAsTheServerDoes() {
        val messages = JSONObject(shared("bank_message_examples.json")).getJSONArray("messages")
        val wrong = mutableListOf<String>()
        for (index in 0 until messages.length()) {
            val one = messages.getJSONObject(index)
            fun text(name: String) = if (one.isNull(name)) null else one.getString(name)
            val expected = listOf(
                one.getString("result"), text("bank"), text("amount"),
                text("payer"), text("payer_number"), text("reference"),
            )
            val read = said(reader.read(text("sender"), one.getString("text")))
            if (read != expected) wrong += "${text("sender")}: ${one.getString("text")}\n  is $read\n  not $expected"
        }
        assertTrue("There should be many messages", messages.length() >= 50)
        assertEquals("", wrong.joinToString("\n"))
    }

    @Test
    fun everyPatternWorksHere() {
        val flags = Pattern.CASE_INSENSITIVE or Pattern.UNICODE_CASE or Pattern.DOTALL
        fun patterns(from: JSONObject, name: String): List<String> {
            val list = from.optJSONArray(name) ?: JSONArray()
            return (0 until list.length()).map { list.getString(it) }
        }
        val banks = rules.getJSONArray("banks")
        for (part in (0 until banks.length()).map { banks.getJSONObject(it) } + rules.getJSONObject("common")) {
            for (name in listOf("money_in", "payer", "payer_number", "reference")) {
                for (pattern in patterns(part, name)) {
                    assertEquals(pattern, 1, Pattern.compile(pattern, flags).matcher("").groupCount())
                }
            }
            patterns(part, "refuse").forEach { Pattern.compile(it, flags) }
        }
        patterns(rules, "refuse").forEach { Pattern.compile(it, flags) }
        for (name in listOf("has_amount", "before_balance")) Pattern.compile(rules.getString(name), flags)
    }

    @Test
    fun aMessageFromAnybodyElseIsNotLookedAt() {
        assertFalse(reader.isFromABank("+251911223344"))
        assertFalse(reader.isFromABank(null))
        assertTrue(reader.isFromABank("cbe birr"))
        assertEquals(Reading.OTHER, reader.read("0911223344", "You have received ETB 500.00 from Abebe").result)
    }

    @Test
    fun onlyTheBanksThatWereChosenAreRead() {
        val telebirr = JSONObject(rules.toString())
        val banks = telebirr.getJSONArray("banks")
        telebirr.put("banks", JSONArray().put(banks.getJSONObject(0)))
        val one = BankReader(telebirr)
        assertTrue(one.isFromABank("127"))
        assertFalse(one.isFromABank("CBE"))
    }

    @Test
    fun aMessageThatCouldNotBeReadIsShownWithoutWhatIsPrivate() {
        val hidden = reader.hidden(
            "Dear Hana, your account 1000222233334 has got ETB 1,250.00 credit from Dawit Tesfaye.\n" +
                "Current balance is ETB 98,765.43",
        )
        assertFalse(hidden, hidden.contains("Hana") || hidden.contains("Dawit") || hidden.contains("Tesfaye"))
        assertFalse(hidden, Regex("[1-9]").containsMatchIn(hidden))
        assertFalse("The balance is left out", hidden.contains("00,000"))
        assertTrue(hidden, hidden.contains("your account 0000000000000"))
        assertTrue(hidden, hidden.contains("ETB 0,000.00 credit from xxxxx xxxxxxx"))
    }

    @Test
    fun aPatternThisPhoneCannotReadDoesNotStopTheOthers() {
        val broken = JSONObject(rules.toString())
        broken.getJSONObject("common").getJSONArray("money_in").put(0, "credited (")
        val reading = BankReader(broken).read("127", "Dear Hana You have received ETB 500.00 from Abebe Kebede(2519****0017)")
        assertEquals(Reading.MONEY, reading.result)
        assertEquals("500.00", reading.amount?.toPlainString())
    }
}
