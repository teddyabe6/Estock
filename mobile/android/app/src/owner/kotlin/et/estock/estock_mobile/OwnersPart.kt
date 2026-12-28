package et.estock.estock_mobile

import android.content.Context
import et.suqe.bank_messages.BankMessages

/** The owner's app reads the bank's messages, once its owner says so. The usual app's is in src/shop. */
internal object OwnersPart {
    const val IS_HERE = true
    val permissions get() = BankMessages.permissions

    fun call(context: Context, what: String, given: String): String = BankMessages.call(context, what, given)
}
