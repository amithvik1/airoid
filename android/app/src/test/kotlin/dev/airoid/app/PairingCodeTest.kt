package dev.airoid.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class PairingCodeTest {
    private val fp = "a".repeat(64)
    private val token = "0".repeat(32)

    @Test fun readsTheMacsCode() =
        assertEquals(PairingCode(fp, token), PairingCode.parse("airoid://pair?fp=$fp&token=$token"))

    @Test fun readsWhereTheMacIs() {
        val code = "airoid://pair?fp=$fp&token=$token"
        assertEquals(PairingCode(fp, token, "192.168.1.5", 47653), PairingCode.parse("$code&host=192.168.1.5&port=47653"))
        assertEquals(PairingCode(fp, token), PairingCode.parse("$code&host=example.com&port=47653"))
    }

    @Test fun refusesAnythingElse() {
        for (text in listOf("", "hello world", "https://pair?fp=$fp&token=$token", "airoid://pair?fp=$fp", "airoid://pair?fp=12&token=$token"))
            assertNull(text, PairingCode.parse(text))
    }
}
