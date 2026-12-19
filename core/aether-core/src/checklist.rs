//! Checkbox extraction for a single snapshot. Comrak identifies list items,
//! the original source supplies the text and offsets. No Markdown round trip.
use crate::markdown_ast::{Document, source_lines};
use comrak::{Arena, Options, nodes::NodeValue, parse_document};
use jiff::civil::Date;

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct ChecklistEntry {
    pub line_utf16: u64,
    pub mark_utf16: u64,
    pub raw: String,
    pub title: String,
    pub checked: bool,
    pub due_iso: Option<String>,
    pub check_date: bool,
}

// Only accept one explicit, terminal, unambiguous date. No implied timezone,
// relative dates or guessing which date in a sentence is a deadline.
fn due(text: &str) -> (&str, Option<String>, bool) {
    let clean = text.trim_end();
    let count = clean.matches("[due::").count() + clean.matches('📅').count();
    if count == 0 {
        return (text, None, false);
    }
    let fail = (text, None, true);
    if count != 1 {
        return fail;
    }
    let pair = if let Some(pair) = clean
        .strip_suffix(']')
        .and_then(|s| s.rsplit_once("[due::"))
    {
        pair
    } else if let Some(pair) = clean.rsplit_once('📅') {
        pair
    } else {
        return fail;
    };
    let (prefix, value) = pair;
    let raw = value.trim();
    let bytes = raw.as_bytes();
    if prefix.trim().is_empty()
        || !prefix.ends_with(char::is_whitespace)
        || !value.starts_with(char::is_whitespace)
        || bytes.len() != 10
        || bytes[4] != b'-'
        || bytes[7] != b'-'
        || !bytes
            .iter()
            .enumerate()
            .all(|(i, c)| i == 4 || i == 7 || c.is_ascii_digit())
        || raw.starts_with("0000")
        || raw.parse::<Date>().is_err()
    {
        return fail;
    }
    (prefix.trim_end(), Some(raw.to_string()), false)
}

/// Run on a worker. Count CRLF, a leading BOM and non-BMP characters exactly
/// as native editors do. Leave code, YAML and quoted examples alone.
#[uniffi::export]
pub fn checklist_entries(source: String) -> Vec<ChecklistEntry> {
    if !source
        .as_bytes()
        .windows(3)
        .any(|s| matches!(s, b"[ ]" | b"[x]" | b"[X]"))
    {
        return Vec::new();
    }
    let doc = Document::from_source(&source);
    let body = doc.body();
    let mut offset = source[..source.len() - body.len()].encode_utf16().count() as u64;
    let arena = Arena::new();
    let mut options = Options::default();
    options.extension.tasklist = true;
    let root = parse_document(&arena, body, &options);
    let mut marks = root
        .descendants()
        .filter_map(|node| {
            let data = node.data.borrow();
            let NodeValue::TaskItem(item) = &data.value else {
                return None;
            };
            Some((data.sourcepos.start.line, item.symbol))
        })
        .peekable();
    let mut tasks = Vec::new();
    for (i, line) in source_lines(body).enumerate() {
        let start = offset;
        offset += line.encode_utf16().count() as u64;
        let Some(&(number, symbol)) = marks.peek() else {
            break;
        };
        if i + 1 != number {
            continue;
        }
        marks.next();
        let raw = line.trim_end_matches(['\r', '\n']);
        let Some((marker, text)) = raw.split_once('[') else {
            continue;
        };
        let marker_text = marker.trim();
        let ordered = marker_text
            .strip_suffix(['.', ')'])
            .is_some_and(|digits| !digits.is_empty() && digits.bytes().all(|b| b.is_ascii_digit()));
        if !(ordered || matches!(marker_text, "-" | "*" | "+")) || !marker.ends_with([' ', '\t']) {
            continue;
        }
        let checked = symbol.is_some();
        let Some(rest) = text.strip_prefix(match symbol {
            None => " ]",
            Some('x') => "x]",
            Some('X') => "X]",
            _ => continue,
        }) else {
            continue;
        };
        if !rest.starts_with([' ', '\t']) || rest.trim().is_empty() {
            continue;
        }
        let (title, due_iso, check_date) = due(rest.trim_start());
        tasks.push(ChecklistEntry {
            line_utf16: start,
            mark_utf16: start + marker.encode_utf16().count() as u64 + 1,
            raw: raw.to_owned(),
            title: title.to_owned(),
            checked,
            due_iso,
            check_date,
        });
    }
    tasks
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ignores_examples_and_keeps_utf16() {
        let header = "\u{feff}---\r\n- [ ] ignore\r\n---\r\n# ⚙️ 📝\r\n\r\n";
        let body = "- [ ] Revise α 📅 2028-02-29\r\n  + [X] Nested e\u{301}\r\n\r\n1. [x] Ordered\r\n\r\n> - [ ] Quote\r\n\r\n    - [ ] Indented code\r\n\r\n~~~md\r\n- [ ] Example\r\n~~~\r\n";
        let text = format!("{header}{body}");
        let entries = checklist_entries(text.clone());
        assert_eq!(entries.len(), 3);
        assert_eq!(entries[0].line_utf16, header.encode_utf16().count() as u64);
        assert_eq!(entries[0].title, "Revise α");
        assert_eq!(entries[0].due_iso.as_deref(), Some("2028-02-29"));
        assert_eq!(entries[1].title, "Nested e\u{301}");
        assert_eq!(entries[2].title, "Ordered");
        for (entry, symbol) in entries.iter().zip([' ', 'X', 'x']) {
            let actual = text.encode_utf16().nth(entry.mark_utf16 as usize);
            assert_eq!(actual, Some(symbol as u16));
            assert_eq!(entry.checked, symbol != ' ');
        }
    }

    #[test]
    fn accepts_only_unambiguous_explicit_deadlines() {
        for bad in [
            "Study [due:: 2026-02-29]",
            "Study 📅 2027-04-31",
            "Read [due:: 2027-06-31]",
            "Read [due:: 2027-03-09] or 📅 2027-03-10",
            "Revise 📅 30/06/26",
            "Read [due:: 2027-03-09] later",
            "Read [due:: 0000-01-01]",
            "Try [due:: 2027-03-09T23:59:00]",
            "Run [due:: 2027/03/05]",
            "Study 📅",
        ] {
            assert_eq!(due(bad), (bad, None, true));
        }
        assert_eq!(
            due("Read [due:: 2027-02-28]"),
            ("Read", Some("2027-02-28".into()), false)
        );
        assert_eq!(due("Note tomorrow"), ("Note tomorrow", None, false));
        assert_eq!(due("Write `[due:: 2027-02-28]`").1, None);
        assert_eq!(
            checklist_entries("🧲\r\r- [ ] Test\r".into())[0].mark_utf16,
            7
        );
        assert_eq!(
            checklist_entries("\u{feff}- [X] Done".into())[0].mark_utf16,
            4
        );
    }
}
