//! Carry extraction coordinates forward without treating the text as a verified
//! quotation from a PDF. The .md and the original remain independently usable.
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::BTreeMap;

pub(crate) fn hash(bytes: &[u8]) -> String {
    use std::fmt::Write;
    let mut out = String::with_capacity(64);
    for byte in Sha256::digest(bytes) {
        let _ = write!(out, "{byte:02x}");
    }
    out
}

#[derive(Deserialize)]
struct Scan {
    original_sha256: String,
    pages: BTreeMap<u32, String>,
}

#[derive(Serialize)]
pub(crate) struct PageMap<'a> {
    pub version: u32,
    pub note_sha256: String,
    pub original_sha256: &'a str,
    pub pages: &'a [Location],
}

#[derive(Serialize, Debug)]
pub(crate) struct Location {
    pub page: u32,
    pub start: usize,
    pub end: usize,
    pub ocr: bool,
}

/// A scan produced before the Rust import may belong to a replaced file.
/// Reject unbound results. Limit both the number of pages and decoded text.
fn verified_scan(data: Option<&str>, digest: &str, count: u32) -> Option<Scan> {
    let data = data.filter(|s| s.len() <= 3_000_000)?;
    let scan: Scan = serde_json::from_str(data).ok()?;
    (scan.original_sha256 == digest
        && scan.pages.len() <= 16
        && scan.pages.iter().all(|(n, text)| {
            *n > 0
                && *n <= count
                && text.len() <= 128_000
                && !text.contains('\0')
                && !text.trim().is_empty()
        }))
    .then_some(scan)
}

/// The source might itself contain a page marker. Only accept the exact
/// expected sequence. If it cannot be established, fall back to the original
/// unmarked render and do not advertise page references.
pub(crate) fn annotate(
    marked: &str,
    count: u32,
    original_hash: &str,
    recognized: Option<&str>,
) -> Option<(String, Vec<Location>)> {
    use std::fmt::Write;
    let scan = verified_scan(recognized, original_hash, count);
    let mut cuts = Vec::new();
    let mut offset = 0;
    for line in marked.split_inclusive('\n') {
        if line.starts_with("<!-- page ") && line.trim_end().ends_with(" -->") {
            if line.trim_end() != format!("<!-- page {} -->", cuts.len() + 1) {
                return None;
            }
            cuts.push((offset, offset + line.len()));
        }
        offset += line.len();
    }
    if count == 0 || cuts.len() != count as usize || cuts[0].0 != 0 {
        return None;
    }
    let mut body = String::with_capacity(marked.len());
    let mut locations = Vec::new();
    let last = marked
        .rfind("\n---\n\n## Form Fields\n")
        .unwrap_or(marked.len());
    if last < cuts.last()?.1 {
        return None;
    }
    cuts.push((last, last));
    for (i, pair) in cuts.windows(2).enumerate() {
        let page = i as u32 + 1;
        let parsed = marked[pair[0].1..pair[1].0].trim();
        if !body.is_empty() {
            body.push_str("\n\n");
        }
        write!(body, "### PDF page {page}\n\n").ok()?;
        let start = body.len();
        body.push_str(parsed);
        let end = body.len();
        if end > start {
            locations.push(Location {
                page,
                start,
                end,
                ocr: false,
            });
        }
        if let Some(text) = scan.as_ref().and_then(|s| s.pages.get(&page)) {
            if end > start {
                body.push_str("\n\n");
            }
            body.push_str("**Scan text · check against the original**\n\n");
            let start = body.len();
            // Store as literal fenced text, including bracketed citations,
            // formula syntax and checkbox examples. Never activate OCR as rich content.
            let width = text
                .split('\n')
                .map(|s| s.trim_start().bytes().take_while(|b| *b == b'~').count())
                .max()
                .unwrap_or(0);
            let fence = "~".repeat(width.saturating_add(1).max(3));
            write!(body, "{fence}text\n{}\n{fence}", text.trim()).ok()?;
            locations.push(Location {
                page,
                start,
                end: body.len(),
                ocr: true,
            });
        } else if parsed.is_empty() {
            body.push_str("_No selectable text was extracted. Check the original PDF._");
        }
    }
    body.push_str(&marked[last..]);
    Some((body, locations))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn source_integrity_and_page_alignment() {
        let pages = "<!-- page 1 -->\n\nTorque 🧲\n\n<!-- page 2 -->\n\n";
        let scan = r#"{"original_sha256":"same","pages":{"2":"Force = 17 N\n~~~\n- [ ] example"}}"#;
        let (out, rows) = annotate(pages, 2, "same", Some(scan)).unwrap();
        assert_eq!(&out[rows[0].start..rows[0].end], "Torque 🧲");
        assert_eq!(rows[1].page, 2);
        assert!(rows[1].ocr);
        assert!(out.contains("~~~~text\nForce = 17 N"));
        assert!(crate::checklist::checklist_entries(out).is_empty());
        for (hash, raw) in [("changed", scan), ("same", "broken")] {
            let (out, rows) = annotate(pages, 2, hash, Some(raw)).unwrap();
            assert_eq!(rows.len(), 1);
            assert!(!out.contains("Force"));
        }
        assert!(annotate(pages, 3, "same", None).is_none());
        assert!(annotate(&pages.replace("page 2", "page 1"), 2, "same", None).is_none());
    }
}
