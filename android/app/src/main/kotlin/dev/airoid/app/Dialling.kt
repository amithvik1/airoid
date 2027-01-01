package dev.airoid.app

import android.app.Notification

// Codes that tell the network to forward calls, which lasts long after the Mac is unpaired.
private val forwarding = Regex("""[*#]{1,2}(002|004|21|61|62|67)[*#].*""")

/** The number without its spacing, or null if it holds anything a dial pad cannot type, or a forwarding code. */
fun dialable(number: String): String? = number.filterNot { it in " -().\u00a0" }
    .takeIf { it.length <= 40 && it.matches(Regex("""\+?[0-9*#]+""")) && !it.matches(forwarding) }

/** Where and what to text, or null if the Mac asked for something that should not be sent. */
fun textToSend(number: String, text: String): Pair<String, String>? {
    val to = dialable(number)?.takeIf { '*' !in it && '#' !in it } ?: return null
    return if (text.isBlank() || text.length > 1_000) null else to to text
}

/** A web address and nothing else, which is all either side opens for the other. */
fun webAddress(text: String): Boolean =
    text.length <= 2_000 && text.matches(Regex("""https?://\S+""", RegexOption.IGNORE_CASE))

/** The one dial pad key in `digit`, or null. */
fun toneKey(digit: String): Char? = digit.singleOrNull()?.takeIf { it in "0123456789*#" }

/** A name that stays in the folder it is saved to. */
fun safeName(name: String): String = name.substringAfterLast('/').substringAfterLast('\\')
    .filterNot { it < ' ' || it == ':' }.trimStart('.', ' ').takeLast(100).ifEmpty { "file" }

/** Text the Mac can take in one message, even if every character needs escaping; else null. */
fun clipText(text: CharSequence?): String? = text?.toString()?.takeIf { it.isNotEmpty() && it.length <= 20_000 }

/** Whether the Mac should show a notification: not ours, ongoing ones, group headings, calls or empty ones. */
fun mirrored(own: Boolean, flags: Int, category: String?, title: CharSequence?, text: CharSequence?): Boolean =
    !own && flags and (Notification.FLAG_ONGOING_EVENT or Notification.FLAG_GROUP_SUMMARY or Notification.FLAG_LOCAL_ONLY) == 0 &&
        category !in setOf(Notification.CATEGORY_CALL, Notification.CATEGORY_TRANSPORT, Notification.CATEGORY_PROGRESS) &&
        !(title.isNullOrBlank() && text.isNullOrBlank())

/** "name<tab>number" lines, a few hundred to a message: the Mac takes 64 KB at most. */
fun contactParts(contacts: List<Pair<String, String>>): List<String> {
    fun flat(text: String, most: Int) = text.replace('\t', ' ').replace('\n', ' ').take(most)
    val lines = contacts.map { (name, number) -> flat(name, 60) to flat(number, 40) }
        .filter { (name, number) -> name.isNotBlank() && number.isNotBlank() }
        .distinctBy { (name, number) -> name to number.filterNot { it == ' ' || it == '-' } }
        .map { (name, number) -> "$name\t$number\n" }
    return lines.chunked(200) { it.joinToString("") }.ifEmpty { listOf("") }
}
