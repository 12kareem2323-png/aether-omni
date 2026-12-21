package io.github.kareem2323.aetheromni.core

import com.google.zxing.*
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.qrcode.*
import java.nio.file.Files
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.first
import kotlin.test.*

class TransferTest {
    @Test fun watchCopiesHaveLinkableDistinctTitlesAndKeepTheirWords() {
        val topic = WristEntry(newId(), WristEntry.Kind.DONE, "Résumé [[beam]] #1 | lab")
        val first = topic.receivedNote(emptyList())
        assertEquals("Résumé beam 1 lab", first.title)
        assertEquals("- [x] Résumé [[beam]] #1 | lab", first.body)
        val copy = topic.copy(id = newId(), text = "Resume beam 1 LAB")
        val second = copy.receivedNote(listOf(first))
        assertEquals("Resume beam 1 LAB (2)", second.title)
        assertEquals("wrist/${copy.id}", second.receipt)
        assertEquals("[[Resume beam 1 LAB (2)]]", uniqueLink(second, listOf(first, second)))
        val third = copy.receivedNote(listOf(first, second.copy(removed = true)))
        assertEquals("Resume beam 1 LAB (3)", third.title)
        assertEquals("Watch task", copy.copy(text = "[#]|").receivedNote(emptyList()).title)
    }

    @Test fun longWatchTitlesPreserveUnicodeAndVerbatimMultilineNotes() {
        val input = "\n" + "a".repeat(63) + "🧲 force\nA second line"
        val entry = WristEntry(newId(), WristEntry.Kind.NOTE, input)
        val received = entry.receivedNote(emptyList())
        assertEquals("a".repeat(63), received.title)
        assertEquals(input, received.body)
        assertTrue(received.hasLinkTitle())
        assertEquals("Watch note", entry.asNote().title)
    }

    @Test fun literalWatchTaskSurvivesCommentsAndCompletion() {
        val task = WristEntry(newId(), WristEntry.Kind.TASK, "Explain <!-- HTML --> and - [ ] text")
        val original = task.asNote().copy(id = task.id)
        assertEquals(task, WristEntry.from(original))
        val changed = task.toggleOnWatch(original)
        val done = WristEntry.from(changed)
        assertEquals(task.copy(kind = WristEntry.Kind.DONE), done)
        assertEquals(original, done.toggleOnWatch(changed))
    }

    @Test fun watchQrReadableAtSmallRoundWatchSize() {
        for (sample in listOf("Read chapter 2", "طاقة الحركة", "Résumé ☕ ".repeat(35))) {
            val original = WristEntry(newId(), WristEntry.Kind.TASK, sample)
            val chunks = original.frames()
            var scan = Scan()
            for (part in chunks.reversed() + chunks.first()) {
                val bitmap = QRCodeWriter().encode(part, BarcodeFormat.QR_CODE, 248, 248)
                val pixels = IntArray(248 * 248) { if (bitmap[it % 248,it / 248]) 0xff000000.toInt() else -1 }
                val code = QRCodeReader().decode(BinaryBitmap(HybridBinarizer(RGBLuminanceSource(248, 248, pixels))))
                scan = scan.add(code.text)
            }
            assertEquals(original, scan.entry())
        }
    }

    @Test fun noLinksOrMixedOrCorruptFrames() {
        val a = WristEntry(newId(), WristEntry.Kind.NOTE, "x".repeat(200)).frames()
        val b = WristEntry(newId(), WristEntry.Kind.NOTE, "y".repeat(200)).frames()
        assertFails { Scan().add("https://example.com") }
        assertFails { Scan().add(a.first()).add(b.last()) }
        assertFails { Scan().add(a.first()).entry() }
        assertFails { (listOf(a.first().dropLast(2) + "yy") + a.drop(1)).fold(Scan()) { s, code -> s.add(code) }.entry() }
    }

    @Test fun savesLatestDraftAcrossSwitchesAndDeduplicatesWatchDelivery() = runBlocking {
        val dir = Files.createTempDirectory("aether-state").toFile()
        val worker = CoroutineScope(Dispatchers.IO + SupervisorJob())
        try {
            withTimeout(10000) {
                val repo = Library(dir, worker)
                repo.state.first { it.ready }
                val x = repo.save(blankNote("Résumé"))
                val y = repo.save(blankNote("Practical"))
                repeat(120) { i -> repo.edit(if (i % 2 == 0) x.id else y.id) { it.body("Progress $i") } }
                val incoming = WristEntry(newId(), WristEntry.Kind.TASK, "Bring notes")
                val item = repo.save(incoming.asNote())
                repo.edit(item.id) { it.copy(removed = true) }
                assertTrue(repo.save(incoming.asNote()).removed)
                repo.state.first { it.pending.isEmpty() }
                val disk = Notebook(dir).read()
                assertEquals(0, disk.unreadable)
                assertEquals(3, disk.notes.size)
                assertEquals("Progress 118", disk.notes.first { it.id == x.id }.body)
                assertEquals("Progress 119", disk.notes.first { it.id == y.id }.body)
                assertEquals(item.id, disk.notes.first { it.removed }.id)
            }
        } finally { worker.coroutineContext.job.cancelAndJoin(); dir.deleteRecursively() }
    }
}
