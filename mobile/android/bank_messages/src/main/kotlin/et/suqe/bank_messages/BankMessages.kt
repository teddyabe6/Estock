package et.suqe.bank_messages

import android.Manifest
import android.content.Context
import org.json.JSONObject

/** The one way in from the rest of the app. */
object BankMessages {
    /** What its owner is asked for, and nothing is read without. */
    val permissions = arrayOf(Manifest.permission.RECEIVE_SMS, Manifest.permission.READ_SMS)

    /** [what] to do, with [given] and the answer both JSON. Not for the main thread: it may take seconds. */
    fun call(context: Context, what: String, given: String): String {
        val phone = Phone(context)
        val args = JSONObject(given)
        val answer = when (what) {
            "state" -> phone.state(args)
            "start" -> phone.start(args)
            "change_banks" -> phone.changeBanks(args)
            "stop" -> phone.stop(args)
            "look" -> {
                phone.look(evenIfNothing = true)
                phone.state(args)
            }
            "look_back" -> phone.lookBack(args)
            "work_asleep" -> JSONObject().also { phone.askToWorkAsleep() }
            "open_settings" -> JSONObject().also { phone.openSettings() }
            else -> throw IllegalArgumentException("There is no \"$what\" here")
        }
        return answer.toString()
    }
}
