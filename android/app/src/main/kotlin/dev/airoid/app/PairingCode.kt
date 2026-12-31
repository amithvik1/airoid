package dev.airoid.app

import java.net.URI

/** What the Mac's QR code holds. */
data class PairingCode(val fingerprint: String, val token: String, val host: String? = null, val port: Int = 0) {
    companion object {
        fun parse(text: String): PairingCode? {
            val uri = runCatching { URI(text) }.getOrNull() ?: return null
            if (uri.scheme != "airoid" || uri.host != "pair") return null
            val query = uri.query.orEmpty().split('&').associate { it.substringBefore('=') to it.substringAfter('=', "") }
            val fingerprint = query["fp"].orEmpty()
            val token = query["token"].orEmpty()
            if (!fingerprint.matches(Regex("[0-9a-f]{64}")) || !token.matches(Regex("[0-9a-f]{32}"))) return null
            // Where the Mac is now. Only an IPv4 address: nothing that would need looking up.
            val host = query["host"]?.takeIf { it.matches(Regex("""\d{1,3}(\.\d{1,3}){3}""")) }
            val port = query["port"]?.toIntOrNull()?.takeIf { it in 1..65535 }
            return if (host != null && port != null) PairingCode(fingerprint, token, host, port) else PairingCode(fingerprint, token)
        }
    }
}
