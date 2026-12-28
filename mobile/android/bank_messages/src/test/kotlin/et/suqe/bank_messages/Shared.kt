package et.suqe.bank_messages

import java.io.File

/** One of the two files these tests share with the server's own. */
internal fun shared(name: String): String =
    generateSequence(File(".").absoluteFile) { it.parentFile }
        .flatMap { sequenceOf(File(it, "backend/app/data/$name"), File(it, "backend/tests/data/$name")) }
        .first { it.isFile }
        .readText()

/** Where a test may write: anywhere, on a computer. */
internal fun folder(): File? = null
