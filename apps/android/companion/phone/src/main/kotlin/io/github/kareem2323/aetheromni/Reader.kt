package io.github.kareem2323.aetheromni

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.*
import androidx.compose.ui.text.font.*
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.kareem2323.aetheromni.core.*

@Composable
internal fun ReadPart(note: Note, part: TextPart, model: NotebookModel) {
    val lines = remember(note.raw, part) { note.reading(part) }
    val p = palette
    Column(Modifier.fillMaxWidth().padding(vertical = 8.dp)) {
        for (line in lines) {
            if (line.gap) Spacer(Modifier.height(14.dp))
            val task = line.task
            when {
                task != null -> Row(
                    Modifier.fillMaxWidth().heightIn(min = 48.dp).toggleable(
                        value = task.done, enabled = !note.removed, role = Role.Checkbox,
                        onValueChange = { model.toggle(note, task) }
                    ), verticalAlignment = Alignment.CenterVertically
                ) {
                    Checkbox(task.done, onCheckedChange = null,
                        enabled = !note.removed, colors = CheckboxDefaults.colors(
                            checkedColor = p.action, uncheckedColor = p.dim
                        ))
                    Spacer(Modifier.width(12.dp))
                    Passage(line, model)
                }
                line.kind == ReadingLine.Kind.Rule -> HorizontalDivider(
                    Modifier.padding(vertical = 10.dp), color = p.dim.copy(alpha = .46f)
                )
                line.kind == ReadingLine.Kind.Code ->
                    SelectionContainer { Text(line.text, color = p.text, fontFamily = FontFamily.Monospace,
                        fontSize = 15.sp, lineHeight = 23.sp,
                        modifier = Modifier.fillMaxWidth().background(p.card).padding(horizontal = 12.dp)) }
                line.kind == ReadingLine.Kind.Quote -> Row(Modifier.height(IntrinsicSize.Min)) {
                    Spacer(Modifier.width(3.dp).fillMaxHeight().background(p.accent))
                    Spacer(Modifier.width(12.dp))
                    Passage(line, model)
                }
                else -> Passage(line, model)
            }
        }
    }
}

@Composable
private fun Passage(line: ReadingLine, model: NotebookModel) {
    val p = palette
    val size = when (line.kind) {
        ReadingLine.Kind.Title -> 25
        ReadingLine.Kind.Section -> 21
        ReadingLine.Kind.Subhead -> 19
        else -> 17
    }
    val heading = size > 17
    val complete = line.task?.done == true
    val content = remember(line, model, p) {
        buildAnnotatedString {
            for (span in line.spans()) {
                when (span.style) {
                    InkStyle.Plain -> append(span.text)
                    InkStyle.Strong -> withStyle(SpanStyle(fontWeight = FontWeight.Bold)) { append(span.text) }
                    InkStyle.InlineCode -> withStyle(SpanStyle(fontFamily = FontFamily.Monospace, background = p.control)) {
                        append(span.text)
                    }
                    InkStyle.PageLink -> {
                        val target = requireNotNull(span.target)
                        val style = SpanStyle(color = p.accent, textDecoration = TextDecoration.Underline)
                        withLink(LinkAnnotation.Clickable(target, TextLinkStyles(style = style)) {
                            model.followTitle(target)
                        }) { append(span.text) }
                    }
                }
            }
        }
    }
    SelectionContainer {
        Text(content.ifEmpty { AnnotatedString("Untitled task") },
            color = if (complete || line.kind == ReadingLine.Kind.Quote) p.dim else p.text,
            fontSize = size.sp, lineHeight = (size + 9).sp,
            textDecoration = if (complete) TextDecoration.LineThrough else null,
            fontWeight = if (heading) FontWeight.SemiBold else FontWeight.Normal,
            modifier = Modifier.fillMaxWidth().padding(vertical = if (heading) 5.dp else 1.dp))
    }
}
