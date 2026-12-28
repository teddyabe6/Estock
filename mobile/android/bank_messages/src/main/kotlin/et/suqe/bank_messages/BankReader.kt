package et.suqe.bank_messages

import java.math.BigDecimal
import java.math.RoundingMode
import java.util.Locale
import java.util.regex.Pattern
import java.util.regex.PatternSyntaxException
import org.json.JSONArray
import org.json.JSONObject

/** What one message says. */
internal class Reading(
    val result: String,
    val bank: String? = null,
    val amount: BigDecimal? = null,
    val payer: String? = null,
    val payerNumber: String? = null,
    val reference: String? = null,
) {
    companion object {
        /** Money came in. */
        const val MONEY = "money"

        /** Not a bank the owner chose, or nothing that came in. */
        const val OTHER = "other"

        /** From a chosen bank, with an amount in it, and in words we do not know. */
        const val UNREAD = "unread"
    }
}

/**
 * Reads a bank's message by the wording the server sent.
 *
 * The same reading as the server's own (backend/app/services/bank_messages.py), step for step;
 * backend/tests/data/bank_message_examples.json holds both to the same answers. A wording is put right on
 * the server and is here by the next check-in, with no new app.
 */
internal class BankReader(private val rules: JSONObject) {
    /** Its patterns are made when a message of its is read: most messages are from somebody else. */
    private inner class Bank(private val bank: JSONObject) {
        val key: String = bank.getString("key")
        val senders = strings(bank.optJSONArray("senders")).map(::tidySender).toSet()
        val refuse by lazy {
            (strings(rules.optJSONArray("refuse")) + strings(bank.optJSONArray("refuse"))).mapNotNull(::compiled)
        }
        val moneyIn by lazy { part("money_in") }
        val payer by lazy { part("payer") }
        val payerNumber by lazy { part("payer_number") }
        val reference by lazy { part("reference") }

        /** The bank's own patterns first, then the ones it shares with the rest. */
        private fun part(name: String): List<Pattern> {
            val shared = if (bank.optBoolean("common")) rules.optJSONObject("common")?.optJSONArray(name) else null
            return (strings(bank.optJSONArray(name)) + strings(shared)).mapNotNull(::compiled)
        }
    }

    private val beforeBalance by lazy { compiled(rules.optString("before_balance")) }
    private val hasAmount by lazy { compiled(rules.optString("has_amount")) }
    private val words by lazy { strings(rules.optJSONArray("words")).toSet() }
    private val banks: List<Bank> = (rules.optJSONArray("banks") ?: JSONArray()).let { list ->
        (0 until list.length()).map { Bank(list.getJSONObject(it)) }
    }

    /** Whether a message is from a bank the owner chose. The text of any other is never looked at. */
    fun isFromABank(sender: String?): Boolean = bankOf(sender) != null

    private fun bankOf(sender: String?): Bank? {
        val who = tidySender(sender)
        return if (who.isEmpty()) null else banks.firstOrNull { who in it.senders }
    }

    fun read(sender: String?, text: String): Reading {
        val bank = bankOf(sender) ?: return Reading(Reading.OTHER)
        val whole = tidy(text)
        val head = beforeTheBalance(whole)

        if (bank.refuse.any { it.matcher(head).find() }) return Reading(Reading.OTHER)
        val amount = first(bank.moneyIn, head)?.replace(",", "")?.toBigDecimalOrNull()
        if (amount == null || amount.signum() == 0) {
            val hasMoney = hasAmount?.matcher(head)?.find() == true
            return if (hasMoney) Reading(Reading.UNREAD, bank = bank.key) else Reading(Reading.OTHER)
        }
        return Reading(
            Reading.MONEY,
            bank = bank.key,
            amount = amount.setScale(2, RoundingMode.HALF_EVEN),
            payer = name(first(bank.payer, head)),
            payerNumber = first(bank.payerNumber, head),
            reference = first(bank.reference, whole)?.uppercase(Locale.ROOT),
        )
    }

    /** No balance is read, kept or sent: everything from the word for it on is left alone. */
    private fun beforeTheBalance(whole: String): String {
        val balance = beforeBalance?.matcher(whole) ?: return whole
        return if (balance.find() && balance.start() > 0) whole.substring(0, balance.start()).trim(' ', '\n') else whole
    }

    /**
     * A message that could not be read, as its owner may show it to us: the words banks use stay,
     * and every other word becomes x and every digit 0. Without the balance and what follows it.
     */
    fun hidden(text: String): String {
        val out = StringBuilder()
        val word = StringBuilder()
        fun endWord() {
            val known = word.toString().lowercase(Locale.ROOT) in words
            if (known) out.append(word) else repeat(word.length) { out.append('x') }
            word.setLength(0)
        }
        for (char in beforeTheBalance(tidy(text))) {
            if (char.isLetter()) {
                word.append(char)
            } else {
                endWord()
                out.append(if (char.isDigit()) '0' else char)
            }
        }
        endWord()
        return out.toString()
    }

    companion object {
        /** Longest a payer's name is kept. */
        private const val NAME_LIMIT = 80
        private const val FLAGS = Pattern.CASE_INSENSITIVE or Pattern.UNICODE_CASE or Pattern.DOTALL

        /** Null for one this phone cannot read: the others go on working without it. */
        private fun compiled(pattern: String?): Pattern? =
            if (pattern.isNullOrEmpty()) {
                null
            } else {
                try {
                    Pattern.compile(pattern, FLAGS)
                } catch (_: PatternSyntaxException) {
                    null
                }
            }

        private fun strings(list: JSONArray?): List<String> =
            if (list == null) listOf() else (0 until list.length()).map { list.getString(it) }

        private fun first(patterns: List<Pattern>, text: String): String? {
            for (pattern in patterns) {
                val found = pattern.matcher(text)
                if (found.find()) return found.group(1)
            }
            return null
        }

        private fun name(raw: String?): String? {
            val name = (raw ?: return null)
                .split(' ', '\n')
                .filter { it.isNotEmpty() }
                .joinToString(" ")
                .trim { it in " .,;:-'\"" }
                .take(NAME_LIMIT)
                .trim()
            return if (name.count { it.isLetter() } >= 2) name else null
        }

        private fun isUnseen(char: Char): Boolean = when (char) {
            '\u00AD', '\uFEFF', in '\u200B'..'\u200F', in '\u202A'..'\u202E', in '\u2060'..'\u2064' -> true
            else -> false
        }

        private fun isLineBreak(char: Char): Boolean = when (char) {
            '\n', '\r', '\u2028', '\u2029', '\u0085', '\u000B', '\u000C' -> true
            else -> false
        }

        private fun isSpace(char: Char): Boolean = when (char) {
            '\t', ' ', '\u00A0', '\u1680', '\u202F', '\u205F', '\u3000', in '\u2000'..'\u200A' -> true
            else -> false
        }

        /** One kind of space, one between words, and nothing that cannot be seen. */
        fun tidy(text: String): String {
            val out = StringBuilder(text.length)
            var gap: Char? = null
            for (char in text) {
                when {
                    isUnseen(char) -> {}
                    isLineBreak(char) -> gap = '\n'
                    isSpace(char) -> gap = gap ?: ' '
                    else -> {
                        if (gap != null && out.isNotEmpty()) out.append(gap)
                        gap = null
                        out.append(char)
                    }
                }
            }
            return out.toString()
        }

        /** "CBE Birr", "CBEBirr" and "CBE-BIRR" are one sender. */
        fun tidySender(sender: String?): String =
            (sender ?: "").uppercase(Locale.ROOT).filter { it.isLetterOrDigit() }
    }
}
