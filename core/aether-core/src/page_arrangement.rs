//! Move original Markdown slices. The syntax tree supplies boundaries only.
use crate::markdown_ast::{Document, source_lines};
use comrak::{Arena, Options, nodes::NodeValue, parse_document};
use std::{ops::Range, sync::Arc};

#[derive(Clone, Copy, Debug, Eq, PartialEq, uniffi::Enum)]
pub enum PageBlockKind {
    Heading,
    Paragraph,
    List,
    Checklist,
    Quote,
    Code,
    Table,
    Divider,
    Other,
}

#[derive(Clone, uniffi::Record)]
pub struct PageBlockSummary {
    pub kind: PageBlockKind,
    pub preview: String,
    pub line_count: u32,
    /// Absolute UTF-16 offsets of the first and last editable lines in the source.
    pub first_line_offset: u64,
    pub last_line_offset: u64,
    /// New blocks belong below the whole list, even when individual
    /// checklist items can be moved independently in the editor.
    pub insertion_end_offset: u64,
}

struct Block {
    bytes: Range<usize>,
    summary: PageBlockSummary,
}

#[derive(uniffi::Object)]
pub struct PageArrangement {
    source: String,
    prefix_len: usize,
    blocks: Vec<Block>,
    individual_tasks: bool,
}

impl PageArrangement {
    fn parse(source: String, individual_tasks: bool) -> Self {
        let body = Document::from_source(&source).body();
        let prefix_len = source.len() - body.len();
        let mut offset = prefix_len;
        let mut utf16 = source[..prefix_len].encode_utf16().count() as u64;
        let mut line_offsets = Vec::new();
        let lines: Vec<_> = source_lines(body)
            .map(|line| {
                let start = offset;
                offset += line.len();
                line_offsets.push(utf16);
                utf16 += line.encode_utf16().count() as u64;
                start..start + line.trim_end_matches(['\r', '\n']).len()
            })
            .collect();
        let arena = Arena::new();
        let mut options = Options::default();
        options.extension.table = true;
        options.extension.tasklist = true;
        let ast = parse_document(&arena, body, &options);
        let mut blocks = Vec::new();
        for node in ast.children() {
            let data = node.data.borrow();
            let pos = data.sourcepos;
            let Some(first) = pos.start.line.checked_sub(1) else {
                continue;
            };
            let mut end = pos.end.line.min(lines.len());
            // A list or code block can own trailing blank lines in CommonMark.
            // Keep those separators in their original positions between blocks.
            while end > first
                && source[lines[end - 1].clone()]
                    .trim_matches([' ', '\t'])
                    .is_empty()
            {
                end -= 1;
            }
            if first >= end {
                continue;
            }
            let kind = match data.value {
                NodeValue::Heading(_) => PageBlockKind::Heading,
                NodeValue::Paragraph => PageBlockKind::Paragraph,
                NodeValue::List(_)
                    if node
                        .children()
                        .any(|item| matches!(item.data.borrow().value, NodeValue::TaskItem(_))) =>
                {
                    PageBlockKind::Checklist
                }
                NodeValue::List(_) => PageBlockKind::List,
                NodeValue::BlockQuote | NodeValue::Alert(_) => PageBlockKind::Quote,
                NodeValue::CodeBlock(_) => PageBlockKind::Code,
                NodeValue::Table(_) => PageBlockKind::Table,
                NodeValue::ThematicBreak(_) => PageBlockKind::Divider,
                _ => PageBlockKind::Other,
            };
            let insertion_end_offset = line_offsets[end - 1];
            let mut append = |start: usize, stop: usize| {
                let preview = source[lines[start].clone()]
                    .trim()
                    .chars()
                    .take(110)
                    .collect();
                blocks.push(Block {
                    bytes: lines[start].start..lines[stop - 1].end,
                    summary: PageBlockSummary {
                        kind,
                        preview,
                        line_count: (stop - start) as u32,
                        first_line_offset: line_offsets[start],
                        last_line_offset: line_offsets[stop - 1],
                        insertion_end_offset,
                    },
                });
            };
            // CommonMark joins neighbouring task lists, even across blank
            // lines. Use top-level item boundaries from the parser so that a
            // move next to another task is lossless. Continuations, indented
            // examples and nested subtasks travel with their parent. Mixed
            // lists still move together.
            if individual_tasks
                && kind == PageBlockKind::Checklist
                && node
                    .children()
                    .all(|n| matches!(n.data.borrow().value, NodeValue::TaskItem(_)))
            {
                let mut start = first;
                for item in node.children().skip(1) {
                    let next = item.data.borrow().sourcepos.start.line.saturating_sub(1);
                    if next <= start || next >= end {
                        continue;
                    }
                    let mut stop = next;
                    while stop > start + 1
                        && source[lines[stop - 1].clone()]
                            .trim_matches([' ', '\t'])
                            .is_empty()
                    {
                        stop -= 1;
                    }
                    append(start, stop);
                    start = next;
                }
                append(start, end);
            } else {
                append(first, end);
            }
        }
        Self {
            source,
            prefix_len,
            blocks,
            individual_tasks,
        }
    }

    fn assemble(&self, order: &[usize], separate: bool) -> String {
        let mut output = String::with_capacity(self.source.len());
        let mut end = 0;
        for (slot, &id) in order.iter().enumerate() {
            let gap = &self.source[end..self.blocks[slot].bytes.start];
            output.push_str(gap);
            if separate
                && slot > 0
                && (order[slot - 1] + 1 != id
                    || self.blocks[id].bytes.start - self.blocks[id - 1].bytes.end != gap.len())
                && matches!(gap, "\n" | "\r\n" | "\r")
            {
                output.push_str(gap);
            }
            output.push_str(&self.source[self.blocks[id].bytes.clone()]);
            end = self.blocks[slot].bytes.end;
        }
        output.push_str(&self.source[end..]);
        output
    }

    fn preserves_blocks(&self, candidate: &Self, order: &[usize]) -> bool {
        self.source[..self.prefix_len] == candidate.source[..candidate.prefix_len]
            && candidate.blocks.len() == order.len()
            && candidate.blocks.iter().zip(order).all(|(after, &id)| {
                let before = &self.blocks[id];
                before.summary.kind == after.summary.kind
                    && self.source[before.bytes.clone()] == candidate.source[after.bytes.clone()]
            })
    }
}

#[uniffi::export]
impl PageArrangement {
    #[uniffi::constructor]
    pub fn new(source: String) -> Arc<Self> {
        Arc::new(Self::parse(source, false))
    }

    /// Inline drag handles operate on tasks. The full-page arrangement
    /// dialog continues to operate on complete lists.
    #[uniffi::constructor]
    pub fn for_editor(source: String) -> Arc<Self> {
        Arc::new(Self::parse(source, true))
    }

    pub fn summaries(&self) -> Vec<PageBlockSummary> {
        self.blocks.iter().map(|b| b.summary.clone()).collect()
    }

    /// Accept a complete permutation. If adjacency would reinterpret a block,
    /// retry with a blank separator at new boundaries, then decline unsafe moves.
    pub fn applying(&self, order: Vec<u32>) -> Option<String> {
        if order.len() != self.blocks.len() {
            return None;
        }
        let order: Vec<usize> = order.into_iter().map(|n| n as usize).collect();
        let mut seen = vec![false; self.blocks.len()];
        for &i in &order {
            if std::mem::replace(seen.get_mut(i)?, true) {
                return None;
            }
        }
        for separate in [false, true] {
            let candidate = Self::parse(self.assemble(&order, separate), self.individual_tasks);
            if self.preserves_blocks(&candidate, &order) {
                return Some(candidate.source);
            }
        }
        None
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn moves_complete_lists_paragraphs_fences_and_tables_losslessly() {
        let prefix = "\u{feff}---\r\n# comment\r\ntitle: 'Énergie'\r\n...\r\n";
        let blocks = [
            "# 🪶",
            "Two lines  \r\nof text.",
            "- [ ] Torque\r\n  - Pivot\r\n- [x] Force",
            "~~~rs\r\nfn demo() {}\r\n~~~",
            "| A | B |\r\n|---|---|\r\n| x | y |",
        ];
        let source = format!("{prefix}{}", blocks.join("\r\n\r\n"));
        let arrangement = PageArrangement::new(source.clone());
        let order = vec![0, 2, 3, 4, 1];
        assert_eq!(arrangement.blocks.len(), blocks.len());
        assert_eq!(
            arrangement.applying(order.clone()),
            Some(format!(
                "{prefix}{}",
                order
                    .iter()
                    .map(|&i| blocks[i as usize])
                    .collect::<Vec<_>>()
                    .join("\r\n\r\n")
            ))
        );
        assert_eq!(arrangement.applying(vec![0, 1, 2, 3, 4]), Some(source));
    }

    #[test]
    fn inline_handles_use_absolute_utf16_offsets_for_whole_blocks() {
        let header = "\u{feff}---\r\ntitle: 🎓\r\n---\r\n";
        let source = format!(
            "{header}# 📓\r\n\r\nA 😀 paragraph\r\ncontinues\r\n\r\n- [ ] One\r\n  - Nested\r\n- [x] Two"
        );
        let rows = PageArrangement::new(source.clone()).summaries();
        let offset =
            |line: &str| source[..source.find(line).unwrap()].encode_utf16().count() as u64;
        assert_eq!(rows.len(), 3);
        for (row, (first, last)) in rows.iter().zip([
            ("# 📓", "# 📓"),
            ("A 😀", "continues"),
            ("- [ ] One", "- [x] Two"),
        ]) {
            assert_eq!(
                (row.first_line_offset, row.last_line_offset),
                (offset(first), offset(last))
            );
        }
        assert_eq!(rows[2].kind, PageBlockKind::Checklist);
    }

    #[test]
    fn refuses_invalid_permutations_and_unclosed_fences_swallowing_a_neighbor() {
        let p = PageArrangement::new("First\n\n~~~\ncode".into());
        for order in [vec![1, 0], vec![1, 1], vec![9, 0], vec![0]] {
            assert!(p.applying(order).is_none());
        }
    }

    #[test]
    fn separates_paragraphs_and_preserves_cr_and_definitions() {
        let p = PageArrangement::new("One\r# Split\rTwo\r".into());
        assert_eq!(
            p.applying(vec![1, 0, 2]).as_deref(),
            Some("# Split\r\rOne\r\rTwo\r")
        );
        let p = PageArrangement::new("[topic]: https://example.org\n\nFirst\n\nLast\n".into());
        assert_eq!(
            p.applying(vec![1, 0]).as_deref(),
            Some("[topic]: https://example.org\n\nLast\n\nFirst\n")
        );
    }

    #[test]
    fn inline_drag_joins_neighbouring_checklists_without_losing_a_task() {
        for newline in ["\n", "\r\n", "\r"] {
            let prefix = ["---", "title: 'Forces 🛒'", "---", ""].join(newline);
            let gap = newline.repeat(2);
            let first = "- [ ] Label axes";
            let second = "- [x] Draw a graph";
            let before = [first, "Calculate the slope.", "Explain the result.", second];
            let doc = format!("{prefix}{}", before.join(&gap));
            let editor = PageArrangement::for_editor(doc.clone());
            let after = editor.applying(vec![1, 2, 0, 3]).unwrap();
            assert_eq!(
                after,
                format!(
                    "{prefix}{}",
                    [before[1], before[2], first, second].join(&gap)
                )
            );
            let moved = PageArrangement::for_editor(after.clone());
            let parts = moved.summaries();
            assert_eq!(parts.len(), 4);
            assert_eq!(parts[2].insertion_end_offset, parts[3].last_line_offset);
            assert_eq!(parts[2].line_count, 1);
            assert_eq!(PageArrangement::new(after).summaries().len(), 3);
            assert_eq!(moved.applying(vec![2, 0, 1, 3]), Some(doc));
        }
    }

    #[test]
    fn inline_task_motion_keeps_children_examples_and_utf16_offsets() {
        let group = "- [ ] Parent 🛞\r\n  - [ ] Child\r\n  - [x] Check the scale";
        let other = "- [x] Plot force";
        let code = "~~~\n- [ ] not a task\n~~~";
        let source = format!("{group}\r\n{other}\n\n{code}\n");
        let page = PageArrangement::for_editor(source.clone());
        let rows = page.summaries();
        assert_eq!(rows.len(), 3);
        assert_eq!(rows[0].line_count, 3);
        assert_eq!(
            rows[1].first_line_offset,
            group.encode_utf16().count() as u64 + 2
        );
        assert_eq!(rows[2].kind, PageBlockKind::Code);
        assert_eq!(page.applying(vec![0, 1, 2]), Some(source));
        assert_eq!(
            page.applying(vec![1, 0, 2]),
            Some(format!("{other}\r\n{group}\n\n{code}\n"))
        );
        let mixed = PageArrangement::for_editor("- [x] First\n- Normal bullet\n- [ ] Last".into());
        assert_eq!(mixed.summaries().len(), 1);
    }

    #[test]
    fn inline_drag_rejects_swallowed_blocks() {
        let page = PageArrangement::for_editor("- [ ] Check\n\n~~~\nnot closed".into());
        assert!(page.applying(vec![1, 0]).is_none());
        assert!(page.applying(vec![0, 0]).is_none());
    }
}
