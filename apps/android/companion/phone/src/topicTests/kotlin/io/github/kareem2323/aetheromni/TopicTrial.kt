package io.github.kareem2323.aetheromni

import android.os.Debug
import android.os.SystemClock
import android.util.Log
import androidx.test.platform.app.InstrumentationRegistry
import io.github.kareem2323.aetheromni.core.*
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

/** The same synthetic technical examples as the Apple companion. These
 * measure retrieval on two small sets, never accuracy on a user's notes. */
class TopicTrial {
    @Test fun retrievesOnlySourcePassages() = runBlocking {
        val runner = InstrumentationRegistry.getInstrumentation()
        val start = SystemClock.elapsedRealtime()
        var queries = 0
        var correct = 0
        var topFive = 0
        var unrelated = 0
        var falseHits = 0
        var relatedButMissing = 0
        var relatedShown = 0
        var highWater = 0L
        openModel(runner.targetContext).use { model ->
            val ranker = TopicRanker(model)
            for (dataset in listOf("study-cases", "study-holdout")) {
                val source = runner.context.assets.open("$dataset.json").bufferedReader().use { JSONObject(it.readText()) }
                val docs = source.getJSONArray("documents")
                val notes = List(docs.length()) {
                    val page = docs.getJSONObject(it)
                    blankNote(page.getString("id"), page.getString("text"))
                }
                val questions = source.getJSONArray("queries")
                for (i in 0 until questions.length()) {
                    val item = questions.getJSONObject(i)
                    val kind = item.getString("type")
                    if (kind == "keyword") continue
                    val page = blankNote("Question", item.getString("text"))
                    val found = ranker.find(page, notes).matches
                    assertEquals(found.size, found.map { it.note.id }.distinct().size)
                    for (match in found) {
                        assertTrue(match.here.isNotBlank() && match.here in page.body)
                        assertTrue(match.there.isNotBlank() && match.there in match.note.body)
                        assertTrue(match.note in notes)
                    }
                    val top = found.firstOrNull()?.note?.title
                    when (kind) {
                        "meaning" -> {
                            queries++
                            val target = item.getString("target")
                            if (top == target) correct++
                            if (found.any { it.note.title == target }) topFive++
                        }
                        "absent" -> { unrelated++; if (top != null) falseHits++ }
                        "related_missing_fact" -> { relatedButMissing++; if (top != null) relatedShown++ }
                    }
                    highWater = maxOf(highWater, Debug.getPss())
                }
            }
        }
        val elapsed = SystemClock.elapsedRealtime() - start
        Log.i("AetherTrial", "top=$correct/$queries inList=$topFive/$queries unrelated=$falseHits/$unrelated " +
            "nearby=$relatedShown/$relatedButMissing elapsedMs=$elapsed sampledPssKiB=$highWater")
        assertEquals(36, queries)
        assertEquals(20, unrelated)
        assertTrue(correct >= 18)
        assertTrue(falseHits <= 2)
    }
}
