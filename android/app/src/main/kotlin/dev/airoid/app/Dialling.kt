package dev.airoid.app

/** The number without its spacing, or null if it holds anything a dial pad cannot type. */
fun dialable(number: String): String? = number.filterNot { it in " -().\u00a0" }
    .takeIf { it.length <= 40 && it.matches(Regex("""\+?[0-9*#]+""")) }

/** The one dial pad key in `digit`, or null. */
fun toneKey(digit: String): Char? = digit.singleOrNull()?.takeIf { it in "0123456789*#" }

/** A name that stays in the folder it is saved to. */
fun safeName(name: String): String = name.substringAfterLast('/').substringAfterLast('\\')
    .filterNot { it < ' ' || it == ':' }.trimStart('.', ' ').takeLast(100).ifEmpty { "file" }

/** Text the Mac can take in one message, even if every character needs escaping; else null. */
fun clipText(text: CharSequence?): String? = text?.toString()?.takeIf { it.isNotEmpty() && it.length <= 20_000 }

/** "name<tab>number" lines, a few hundred to a message: the Mac takes 64 KB at most. */
fun contactParts(contacts: List<Pair<String, String>>): List<String> {
    fun flat(text: String, most: Int) = text.replace('\t', ' ').replace('\n', ' ').take(most)
    val lines = contacts.map { (name, number) -> flat(name, 60) to flat(number, 40) }
        .filter { (name, number) -> name.isNotBlank() && number.isNotBlank() }
        .distinctBy { (name, number) -> name to number.filterNot { it == ' ' || it == '-' } }
        .map { (name, number) -> "$name\t$number\n" }
    return lines.chunked(200) { it.joinToString("") }.ifEmpty { listOf("") }
}
