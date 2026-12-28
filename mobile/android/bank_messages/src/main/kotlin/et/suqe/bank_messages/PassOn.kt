package et.suqe.bank_messages

import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/** Tells the server of the money in the [box], and brings back new wording. */
internal class PassOn(private val box: Box, private val clock: () -> Long = System::currentTimeMillis) {

    private class Answer(val status: Int, val body: JSONObject)

    /**
     * Pass on everything that waits; [evenIfNothing] tells the server that this phone is still
     * there. Returns whether that is done: if not, it is to be tried again.
     */
    fun run(evenIfNothing: Boolean): Boolean = synchronized(ONE_AT_A_TIME) { tellAll(evenIfNothing) }

    private fun tellAll(evenIfNothing: Boolean): Boolean {
        var most = MOST_AT_ONCE
        var isDone = !evenIfNothing
        while (true) {
            val all = box.open { JSONObject(it.toString()) }
            if (!all.optBoolean(Box.ON)) return true
            val waiting = all.getJSONArray(Box.WAITING)
            if (waiting.length() == 0 && isDone) return true
            val batch = (0 until minOf(most, waiting.length())).map { waiting.getJSONObject(it) }

            val answer = try {
                tell(all, batch)
            } catch (_: IOException) {
                return trouble(OFFLINE, isDone = false)
            } catch (_: JSONException) {
                return trouble(SERVER, isDone = false)
            }
            when (answer.status) {
                200 -> {
                    forget(batch)
                    isDone = true
                    refresh(all, answer.body)
                }
                401 -> {
                    // Stopped from the owner's account, or the owner has left the shop.
                    box.stop(STOPPED)
                    return true
                }
                // This app is too old for the server: what waits is kept for the next one.
                426 -> return trouble(UPDATE, isDone = true)
                400, 413, 422 -> {
                    // One the server cannot take must not hold up the others.
                    if (batch.size <= 1) {
                        forget(batch)
                        if (batch.isEmpty()) return trouble(SERVER, isDone = true)
                    }
                    most = maxOf(1, batch.size / 2)
                }
                else -> return trouble(SERVER, isDone = false)
            }
        }
    }

    /** This phone's own switch: the server is told, if it can be, and nothing is kept here. */
    fun stop() {
        val all = box.open { JSONObject(it.toString()) }
        box.stop()
        if (!all.optBoolean(Box.ON)) return
        try {
            call(all, "DELETE", "/payment-check/phone", null)
        } catch (_: IOException) {
            // The server hears no more from it, and its owner can stop it from anywhere.
        } catch (_: JSONException) {
        }
    }

    private fun tell(all: JSONObject, batch: List<JSONObject>): Answer {
        val arrivals = JSONArray()
        for (one in batch) {
            val told = JSONObject(one.toString()).put("received_at", iso(one.getLong("received_at")))
            if (one.has("sent_at")) told.put("sent_at", iso(one.getLong("sent_at")))
            arrivals.put(told)
        }
        val body = JSONObject()
            .put("arrivals", arrivals)
            .put("phone_clock", iso(clock()))
            .put("app_version", all.opt(Box.APP))
            .put("rules_version", all.getJSONObject(Box.RULES).optInt("version"))
        return call(all, "POST", "/payment-check/phone/arrivals", body)
    }

    private fun forget(batch: List<JSONObject>) = box.open { all ->
        val sent = batch.map { it.getString(Box.PRINT) }.toSet()
        val waiting = all.optJSONArray(Box.WAITING) ?: JSONArray()
        val left = JSONArray()
        for (index in 0 until waiting.length()) {
            val one = waiting.getJSONObject(index)
            if (one.getString(Box.PRINT) !in sent) left.put(one)
        }
        if (all.optBoolean(Box.ON)) all.put(Box.WAITING, left)
    }

    /** The server's answer says which wording is newest and which banks its owner chose. */
    private fun refresh(all: JSONObject, said: JSONObject) {
        val mine = all.getJSONObject(Box.RULES)
        val banks = said.optJSONArray("banks")
        val chosen = if (banks == null) null else (0 until banks.length()).map { banks.getString(it) }.toSet()
        val isOld = said.optInt("rules_version") != mine.optInt("version") ||
            (chosen != null && chosen != Box.keys(mine).toSet())
        val newer = if (!isOld) {
            null
        } else {
            try {
                call(all, "GET", "/payment-check/phone/rules", null).takeIf { it.status == 200 }?.body
            } catch (_: IOException) {
                null
            } catch (_: JSONException) {
                null
            }
        }
        box.open {
            if (!it.optBoolean(Box.ON)) return@open
            it.put("told_at", clock())
            it.remove(Box.TROUBLE)
            if (newer != null && newer.optJSONArray("banks") != null) box.putRules(it, newer, clock())
        }
    }

    private fun trouble(what: String, isDone: Boolean): Boolean {
        box.open { if (it.optBoolean(Box.ON)) it.put(Box.TROUBLE, what) }
        return isDone
    }

    private fun call(all: JSONObject, method: String, path: String, body: JSONObject?): Answer {
        val connection = URL(all.getString(Box.SERVER) + path).openConnection() as HttpURLConnection
        try {
            connection.requestMethod = method
            connection.connectTimeout = PATIENCE
            connection.readTimeout = PATIENCE
            connection.useCaches = false
            connection.setRequestProperty("X-Phone-Key", all.getString("key"))
            connection.setRequestProperty("X-App-Edition", "owner")
            if (all.has(Box.APP)) connection.setRequestProperty("X-App-Version", all.getString(Box.APP))
            if (body != null) {
                val bytes = body.toString().toByteArray()
                connection.doOutput = true
                connection.setFixedLengthStreamingMode(bytes.size)
                connection.setRequestProperty("Content-Type", "application/json")
                connection.outputStream.use { it.write(bytes) }
            }
            val status = connection.responseCode
            val text = (if (status < 400) connection.inputStream else connection.errorStream)
                ?.use { it.readBytes().toString(Charsets.UTF_8) }.orEmpty()
            return Answer(status, if (status == 200) JSONObject(text) else JSONObject())
        } finally {
            connection.disconnect()
        }
    }

    companion object {
        /** No way to the server. */
        const val OFFLINE = "offline"

        /** The server is there and could not take it. */
        const val SERVER = "server"

        /** Turned off from the owner's account. */
        const val STOPPED = "stopped"

        /** The server wants a newer app. */
        const val UPDATE = "update"

        /** As many as the server takes in one go. */
        private const val MOST_AT_ONCE = 100

        /** Short: a message is worked on while Android waits, and a job tries again after. */
        private const val PATIENCE = 8_000

        private val ONE_AT_A_TIME = Any()

        fun iso(millis: Long): String =
            SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US)
                .apply { timeZone = TimeZone.getTimeZone("UTC") }
                .format(Date(millis))
    }
}
