package dev.airoid.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.assertNull
import org.junit.Test

class DiallingTest {
    @Test fun onlyDialPadCharacters() {
        assertEquals("+919876543210", dialable("+91 98765-43210"))
        assertEquals("*123#", dialable("*123#"))
        assertNull(dialable(""))
        assertNull(dialable("12;34"))
        assertNull(dialable("tel:123"))
    }

    @Test fun noCodesThatForwardCalls() {
        for (code in listOf("**21*5550100#", "*21#", "##002#", "*#61#", "**004*+15550100#", "* * 67 * 5 #")) assertNull(code, dialable(code))
        assertEquals("*611#", dialable("*611#"))
        assertEquals("*#06#", dialable("*#06#"))
        assertEquals("2161", dialable("2161"))
    }

    @Test fun contactsComeInParts() {
        val many = (1..450).map { "Name $it" to "$it" }
        assertEquals(3, contactParts(many).size)
        assertEquals(listOf("A b\t1 2\n"), contactParts(listOf("A\tb" to "1 2", "A b" to "12", "" to "3")))
        assertEquals(listOf(""), contactParts(emptyList()))
    }

    @Test fun fileNamesStayInTheFolder() {
        assertEquals("passwd", safeName("../../etc/passwd"))
        assertEquals("file", safeName(".."))
        assertEquals("ab.txt", safeName("a\nb.txt"))
    }

    @Test fun onlyTextThatFitsIsSentToTheMac() {
        assertEquals("hi", clipText("hi"))
        assertNull(clipText(""))
        assertNull(clipText(null))
        assertNull(clipText("a".repeat(20_001)))
    }

    @Test fun onlyDialPadKeysMakeTones() {
        assertEquals('#', toneKey("#"))
        assertNull(toneKey("12"))
        assertNull(toneKey("a"))
    }
}

class MirrorTest {
    @Test fun onlyRealMessagesAreMirrored() {
        assertTrue(mirrored(own = false, flags = 0, category = "msg", title = "Mira", text = "hi"))
        assertFalse(mirrored(own = true, flags = 0, category = null, title = "a", text = "b"))
        assertFalse(mirrored(own = false, flags = 0x2 /* ongoing */, category = null, title = "a", text = "b"))
        assertFalse(mirrored(own = false, flags = 0x200 /* group summary */, category = null, title = "a", text = "b"))
        assertFalse(mirrored(own = false, flags = 0, category = "call", title = "a", text = "b"))
        assertFalse(mirrored(own = false, flags = 0, category = null, title = "", text = " "))
    }
}

class TextingTest {
    @Test fun onlyRealTextsToRealNumbersAreSent() {
        assertEquals("+919876543210" to "hi", textToSend("+91 98765 43210", "hi"))
        assertNull(textToSend("VM-BANK", "hi"))
        assertNull(textToSend("*121#", "hi"))
        assertNull(textToSend("98765", "  "))
        assertNull(textToSend("98765", "x".repeat(1_001)))
    }
}

class BrowseTest {
    @Test fun nothingOutsideTheStorageIsServed() {
        val root = java.io.File("/tmp/phone")
        assertEquals("b", inside(root, "a/b")?.name)
        assertNull(inside(root, "../etc"))
        assertNull(inside(root, "a/../../phone2"))
        assertEquals(true, webAddress("https://example.com/a?b=1"))
        assertEquals(false, webAddress("file:///etc/passwd"))
        assertEquals(false, webAddress("intent://x#Intent;end"))
    }
}

class ShareTest {
    @Test fun appsAreLeftOutOrPickedOut() {
        assertTrue(appShown("chat", onlyChosen = false, chosen = emptySet()))
        assertFalse(appShown("chat", onlyChosen = false, chosen = setOf("chat")))
        assertFalse(appShown("chat", onlyChosen = true, chosen = emptySet()))
        assertTrue(appShown("chat", onlyChosen = true, chosen = setOf("chat")))
    }
}
