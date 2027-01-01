package dev.airoid.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class LookTest {
    @Test fun everyAccentCanBeReadOnEitherPage() {
        for (color in listOf(0xC5E384, 0x9ED4C3, 0xBFB3E3, 0x000000, 0xFFFFFF, 0xFFFF00, 0x0000FF)) {
            for (ground in listOf(0x1C1E21, 0xEFF0F2)) {
                val shown = legible(color, ground)
                assertTrue(contrast(shown, ground) >= 4.5)
                assertTrue(contrast(inkOn(shown), shown) >= 4.5)
            }
        }
        assertEquals(0x9ED4C3, legible(0x9ED4C3, 0x1C1E21)) // a pastel stays as picked in the dark
    }
}
