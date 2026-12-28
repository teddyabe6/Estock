package et.suqe.bank_messages

import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.security.SecureRandom
import java.util.concurrent.TimeUnit
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/** One message, as it came or as the phone's inbox has it. */
internal class Message(
    val sender: String?,
    val text: String,
    /** When this phone had it, by its own clock. */
    val receivedAt: Long,
    /** When the bank sent it, by the network's. */
    val sentAt: Long?,
)

/**
 * What this phone remembers, in one file: that it was turned on, the key and the wording the
 * server gave it, and money the server has not been told of yet.
 *
 * Of a message it keeps what is passed on and nothing else. The file is where Android makes no
 * backup of it, so that a new phone does not come up with this one's key.
 */
internal class Box(private val file: File) {

    /** Look into it and change it, while nobody else does. */
    fun <T> open(work: (JSONObject) -> T): T = synchronized(LOCK) {
        val all = read()
        val before = all.toString()
        val result = work(all)
        if (all.toString() != before) write(all)
        result
    }

    val isOn: Boolean get() = open { it.optBoolean(ON) }

    /** Turned on by the owner, on this phone: from [now], and for the banks in [rules]. */
    fun start(server: String, key: String, phone: String, shop: String, rules: JSONObject, now: Long) = open { all ->
        empty(all)
        all.put(ON, true)
        all.put(SERVER, server)
        all.put("key", key)
        all.put("phone", phone)
        all.put("shop", shop)
        all.put("salt", random())
        all.put(LOOKED_UNTIL, now)
        all.put("told_at", now)
        all.put(WAITING, JSONArray())
        all.put(UNREAD, JSONArray())
        all.put(SEEN, JSONObject())
        putRules(all, rules, now)
    }

    /** Off, and nothing kept but [why]. */
    fun stop(why: String? = null) = open { all ->
        empty(all)
        if (why != null) all.put(TROUBLE, why)
    }

    /** New wording, or other banks. A bank that is new here is read from [now], never from before. */
    fun putRules(all: JSONObject, rules: JSONObject, now: Long) {
        val before = all.optJSONObject(SINCE) ?: JSONObject()
        val since = JSONObject()
        for (bank in keys(rules)) since.put(bank, before.optLong(bank, now))
        if (rules.optInt("version") != all.optJSONObject(RULES)?.optInt("version")) readAgain(all)
        all.put(RULES, rules)
        all.put(SINCE, since)
    }

    /** What could not be read may be plain in the new wording: the next look in the inbox reads it again. */
    private fun readAgain(all: JSONObject) {
        val unread = all.optJSONArray(UNREAD) ?: return
        val seen = all.optJSONObject(SEEN) ?: return
        for (index in 0 until unread.length()) {
            val one = unread.getJSONObject(index)
            seen.remove(one.getString(PRINT))
            all.put(LOOKED_UNTIL, minOf(all.getLong(LOOKED_UNTIL), one.getLong("at")))
        }
        all.put(UNREAD, JSONArray())
    }

    /**
     * Keep the money these messages say came in, each message once.
     * Returns whether there is something new to pass on.
     */
    fun take(messages: List<Message>, now: Long): Boolean = open { all ->
        if (messages.isEmpty() || !all.optBoolean(ON)) return@open false
        val reader = BankReader(all.getJSONObject(RULES))
        val since = all.getJSONObject(SINCE)
        val seen = all.getJSONObject(SEEN)
        val waiting = all.getJSONArray(WAITING)
        var isNew = false
        for (message in messages) {
            val reading = reader.read(message.sender, message.text)
            // Nothing from before its owner turned it on.
            if (reading.bank == null || message.receivedAt < since.optLong(reading.bank, Long.MAX_VALUE)) continue
            val print = fingerprint(all.getString("salt"), message)
            if (seen.has(print)) continue
            seen.put(print, message.receivedAt)
            if (reading.result == Reading.UNREAD) {
                val hidden = JSONObject()
                    .put("bank", reading.bank)
                    .put("text", reader.hidden(message.text))
                    .put("at", message.receivedAt)
                    .put(PRINT, print)
                all.put(UNREAD, last(all.getJSONArray(UNREAD).put(hidden), MOST_UNREAD))
                continue
            }
            waiting.put(
                JSONObject()
                    .put("bank", reading.bank)
                    .put("amount", reading.amount!!.toPlainString())
                    .put("payer_name", reading.payer)
                    .put("payer_number", reading.payerNumber)
                    .put("reference", reading.reference)
                    .put("received_at", message.receivedAt)
                    .put("sent_at", message.sentAt)
                    .put(PRINT, print),
            )
            all.put("read", all.optInt("read") + 1)
            isNew = true
        }
        for (print in seen.keys().asSequence().toList()) {
            if (now - seen.getLong(print) > REMEMBERED) seen.remove(print)
        }
        isNew
    }

    private fun read(): JSONObject = try {
        JSONObject(file.readText())
    } catch (_: IOException) {
        JSONObject()
    } catch (_: JSONException) {
        JSONObject()
    }

    /** Whole or not at all: the phone may go off at any moment. */
    private fun write(all: JSONObject) {
        val next = File(file.path + ".new")
        FileOutputStream(next).use {
            it.write(all.toString().toByteArray())
            it.fd.sync()
        }
        if (!next.renameTo(file)) throw IOException("Could not keep ${file.name}")
    }

    companion object {
        const val ON = "on"
        const val SERVER = "server"
        const val APP = "app"
        const val RULES = "rules"
        const val SINCE = "since"
        const val WAITING = "waiting"
        const val UNREAD = "unread"
        const val SEEN = "seen"
        const val TROUBLE = "trouble"
        const val PRINT = "fingerprint"

        /** The inbox has been looked through until then. */
        const val LOOKED_UNTIL = "looked_until"

        private const val MOST_UNREAD = 20
        private val REMEMBERED = TimeUnit.DAYS.toMillis(8)

        /** One for the whole app: the message, the hourly look and the screen each open their own [Box]. */
        private val LOCK = Any()

        private fun empty(all: JSONObject) = all.keys().asSequence().toList().forEach { all.remove(it) }

        fun keys(rules: JSONObject): List<String> {
            val banks = rules.optJSONArray("banks") ?: JSONArray()
            return (0 until banks.length()).map { banks.getJSONObject(it).getString("key") }
        }

        private fun last(list: JSONArray, most: Int): JSONArray {
            val kept = JSONArray()
            for (index in maxOf(0, list.length() - most) until list.length()) kept.put(list.get(index))
            return kept
        }

        private fun random(): String = hex(ByteArray(32).also { SecureRandom().nextBytes(it) })

        private fun hex(bytes: ByteArray): String = bytes.joinToString("") { "%02x".format(it) }

        /**
         * What makes one message itself: the same from the message as it came and from the inbox, or
         * when a network brings it twice. Made with a secret that never leaves this phone, so nobody
         * can try balances and names against it.
         */
        private fun fingerprint(salt: String, message: Message): String {
            val mac = Mac.getInstance("HmacSHA256")
            mac.init(SecretKeySpec(salt.toByteArray(), "HmacSHA256"))
            val words = BankReader.tidySender(message.sender) + "\n" + BankReader.tidy(message.text)
            return hex(mac.doFinal(words.toByteArray()))
        }
    }
}
