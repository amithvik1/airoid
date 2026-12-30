package dev.airoid.app

import java.net.URI

/** What the Mac's QR code holds. */
data class PairingCode(val fingerprint: String, val token: String) {
    companion object {
        fun parse(text: String): PairingCode? {
            val uri = runCatching { URI(text) }.getOrNull() ?: return null
            if (uri.scheme != "airoid" || uri.host != "pair") return null
            val query = uri.query.orEmpty().split('&').associate { it.substringBefore('=') to it.substringAfter('=', "") }
            val fingerprint = query["fp"].orEmpty()
            val token = query["token"].orEmpty()
            if (!fingerprint.matches(Regex("[0-9a-f]{64}")) || !token.matches(Regex("[0-9a-f]{32}"))) return null
            return PairingCode(fingerprint, token)
        }
    }
}
