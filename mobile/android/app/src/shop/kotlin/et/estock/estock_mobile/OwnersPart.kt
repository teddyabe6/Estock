package et.estock.estock_mobile

import android.content.Context

/** In the app that every shop uses, nothing can read a message. The owner's is in src/owner. */
internal object OwnersPart {
    const val IS_HERE = false
    val permissions = emptyArray<String>()

    fun call(context: Context, what: String, given: String): String = throw UnsupportedOperationException(what)
}
