package et.suqe.bank_messages

import androidx.test.platform.app.InstrumentationRegistry
import java.io.File

private val context get() = InstrumentationRegistry.getInstrumentation().context

/** One of the two files these tests share with the server's own: put into the test app, see build.gradle. */
internal fun shared(name: String): String =
    context.assets.open(name).use { it.readBytes().toString(Charsets.UTF_8) }

/** Where a test may write. */
internal fun folder(): File? = context.cacheDir
