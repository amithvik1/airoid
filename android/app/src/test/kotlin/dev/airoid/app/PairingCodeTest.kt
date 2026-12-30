package dev.airoid.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class PairingCodeTest {
    private val fp = "a".repeat(64)
    private val token = "0".repeat(32)

    @Test fun readsTheMacsCode() =
        assertEquals(PairingCode(fp, token), PairingCode.parse("airoid://pair?fp=$fp&token=$token"))

    @Test fun refusesAnythingElse() {
        for (text in listOf("", "hello world", "https://pair?fp=$fp&token=$token", "airoid://pair?fp=$fp", "airoid://pair?fp=12&token=$token"))
            assertNull(text, PairingCode.parse(text))
    }
}
