package et.suqe.bank_messages

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import android.util.Log
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

/**
 * Android calls this for each message that comes, with the app open or not.
 *
 * A message from anybody but the chosen banks is dropped here, its text never looked at.
 */
class MessageReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        // A long message comes in parts.
        val parts = Telephony.Sms.Intents.getMessagesFromIntent(intent).orEmpty().filterNotNull()
        val first = parts.firstOrNull() ?: return
        val phone = Phone(context)
        if (!phone.reads(first.originatingAddress)) return
        val message = Message(
            sender = first.originatingAddress,
            text = parts.joinToString("") { it.messageBody.orEmpty() },
            receivedAt = System.currentTimeMillis(),
            sentAt = first.timestampMillis.takeIf { it > 0 },
        )
        val working = goAsync()
        thread {
            val telling = thread(name = "bank-message") {
                try {
                    phone.came(message)
                } catch (problem: Exception) {
                    // A full phone, say. The hourly look finds the message again, and nobody's
                    // till is taken down for it.
                    Log.w("Suqe", "A bank's message could not be kept", problem)
                }
            }
            // Android gives a message ten seconds. On a slower connection this goes on for as long
            // as the app is left alone, and the job that was asked for does the rest.
            telling.join(TimeUnit.SECONDS.toMillis(8))
            working.finish()
        }
    }
}
