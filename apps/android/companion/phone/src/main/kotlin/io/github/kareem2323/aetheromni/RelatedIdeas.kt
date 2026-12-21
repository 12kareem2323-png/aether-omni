package io.github.kareem2323.aetheromni

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.*
import io.github.kareem2323.aetheromni.core.*
import kotlinx.coroutines.*
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit

// Even with two Android windows open only one inference session may run.
private val sessionSlot = Semaphore(1)

@Composable
internal fun RelatedIdeas(model: NotebookModel, current: Note, pages: List<Note>, close: () -> Unit) {
    val context = LocalContext.current.applicationContext
    val p = palette
    var result by remember(current.raw) { mutableStateOf<TopicResult?>(null) }
    var count by remember { mutableIntStateOf(0) }
    var total by remember { mutableIntStateOf(0) }
    var unavailable by remember { mutableStateOf(false) }
    LaunchedEffect(current, pages) {
        result = null
        unavailable = false
        try {
            val owner = this
            result = withContext(Dispatchers.IO) {
                if (current.index.passages.isEmpty() || pages.none {
                        it.id != current.id && !it.removed && it.index.passages.isNotEmpty()
                    }) return@withContext TopicResult(0, 0, emptyList())
                sessionSlot.withPermit {
                    openModel(context).use { encoder ->
                        TopicRanker(encoder).find(current, pages) { checked, n ->
                            if (checked % 4 == 0 || checked == n) owner.launch {
                                count = checked
                                total = n
                            }
                        }
                    }
                }
            }
        } catch (cancel: CancellationException) { throw cancel }
        catch (_: Exception) { unavailable = true }
        catch (_: LinkageError) { unavailable = true }
    }
    val response = result
    Row(verticalAlignment = Alignment.CenterVertically) {
        TextButton(onClick = close) { Text("Back to links", color = p.accent) }
        Spacer(Modifier.weight(1f))
        Hint("On this device")
    }
    LazyColumn(Modifier.fillMaxWidth().heightIn(max = 450.dp),
        contentPadding = PaddingValues(bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        when {
            unavailable -> item { Hint("Can’t compare passages right now. Your links and word matches are still available.") }
            response == null -> item {
                LinearProgressIndicator(Modifier.fillMaxWidth(), color = p.accent)
                Hint(if (total == 0) "Looking for passages…" else "Compared $count of $total notes")
            }
            response.checked == 0 -> item {
                Hint("Write a sentence in this note and another page to compare them. Private pages, links and code are skipped.")
            }
            else -> {
                item {
                    Hint("Compared ${response.checked} of ${response.eligible} eligible notes, newest first. " +
                        "Check the original wording before linking.")
                }
                if (response.matches.isEmpty()) item { SectionTitle("No close matches") }
                items(response.matches, key = { it.note.id }) { match ->
                    val target = match.note
                    Column(Modifier.fillMaxWidth().surface(p, p.control).padding(16.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Hint("This note")
                        Text(match.here, color = p.text, fontSize = 16.sp)
                        HorizontalDivider(color = p.edge)
                        SectionTitle(target.displayTitle)
                        Text(match.there, color = p.text, fontSize = 16.sp)
                        val link = uniqueLink(target, pages)
                        val linked = current.index.links.any { normalized(it) == normalized(target.title) }
                        Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                            horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                            Pill("Open", Icons.Rounded.NorthEast) { model.open(target, follow = true) }
                            if (linked && link != null) Hint("Linked")
                            else if (link != null) Pill("Add link", Icons.Rounded.Link, primary = true) {
                                val latest = model.library.state.value
                                val live = latest.get(current.id)
                                val other = latest.get(target.id)
                                if (live == null || live.removed || other == null || other.removed ||
                                    live.raw != current.raw || other.raw != target.raw ||
                                    uniqueLink(other, latest.notes) != link) {
                                    close()
                                    model.message("These notes changed. Compare them again.")
                                } else {
                                    val next = live.appendLink(link)
                                    if (next == null) {
                                        close()
                                        model.message("Finish the open code block or comment before adding a link.")
                                    } else if (model.fits(next.note)) {
                                        model.accept(next, false)
                                        model.tray = Tray.None
                                        model.message("Link added at the end of the note")
                                    }
                                }
                            }
                        }
                        if (link == null) Hint("To link this page, give it a unique title without brackets, # or |.")
                    }
                }
            }
        }
    }
}
