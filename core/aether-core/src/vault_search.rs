//! Derived, local body search. Markdown is read as bytes and is never rewritten.
//!
//! Each FTS row is one rendered Markdown block. Its navigation offset is the
//! block's physical line in the original source, counted as Swift UTF-16 units.
use crate::{ImportError, index, markdown_ast::Document};
use anyhow::{Context, Result, ensure};
use comrak::{Arena, Options, nodes::NodeValue, parse_document};
use rusqlite::{Connection, OptionalExtension, Transaction, params};
use std::{
    collections::{HashMap, HashSet, hash_map::DefaultHasher},
    fs,
    hash::{Hash, Hasher},
    path::{Component, Path, PathBuf},
};

const MAX_NOTE: u64 = 16 * 1024 * 1024;
const MAX_RESULTS: u32 = 100;
const SCHEMA_VERSION: i64 = 3;

#[derive(Debug, Clone, uniffi::Record)]
pub struct SearchIndexStatus {
    pub indexed_notes: u64,
    pub updated_notes: u64,
    pub removed_notes: u64,
    pub skipped_notes: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct SearchHighlight {
    pub start: u64,
    pub length: u64,
}

#[derive(Debug, Clone, uniffi::Record)]
pub struct VaultSearchHit {
    pub relative_path: String,
    pub title: String,
    pub folder: String,
    pub excerpt: String,
    pub highlights: Vec<SearchHighlight>,
    pub paragraph_utf16_offset: u64,
}

struct SearchBlock {
    text: String,
    offset: u64,
}

fn exported(error: anyhow::Error) -> ImportError {
    ImportError::Failed {
        detail: format!("{error:#}"),
    }
}

/// Blocking: native clients must call this on their search worker.
/// Read/hash every eligible note so edits with unchanged size/mtime are detected.
#[uniffi::export]
pub fn refresh_vault_search(
    vault: String,
    rebuild: bool,
) -> Result<SearchIndexStatus, ImportError> {
    refresh(Path::new(&vault), rebuild).map_err(exported)
}

/// Search the last completed snapshot. Refresh is explicit so typing does not
/// repeatedly walk the vault. Empty input returns no hits; punctuation/operators
/// are quoted as one literal FTS phrase, never interpreted as query syntax.
#[uniffi::export]
pub fn search_vault(
    vault: String,
    query: String,
    limit: u32,
) -> Result<Vec<VaultSearchHit>, ImportError> {
    (|| {
        let vault = canonical_vault(Path::new(&vault))?;
        let mut db = open(&vault)?;
        // Ranking and excerpt creation must see the same FTS snapshot.
        let tx = db.transaction()?;
        let hits = search(&tx, &query, limit, None)?;
        tx.commit()?;
        Ok(hits)
    })()
    .map_err(exported)
}

/// Re-read only the selected note before navigation. A deleted, renamed,
/// excluded or no-longer-matching note returns None. Current offsets replace
/// stale offsets from the search snapshot.
#[uniffi::export]
pub fn resolve_vault_search_hit(
    vault: String,
    relative_path: String,
    query: String,
) -> Result<Option<VaultSearchHit>, ImportError> {
    (|| {
        let vault = canonical_vault(Path::new(&vault))?;
        let mut db = open(&vault)?;
        let tx = db.transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
        let source = safe_note(&vault, &relative_path).and_then(|path| read_note(&path).ok());
        if let Some(source) = source {
            let digest = fingerprint(&source);
            let previous: Option<String> = tx
                .query_row(
                    "SELECT fingerprint FROM vault_search_notes WHERE path=?1",
                    [&relative_path],
                    |row| row.get(0),
                )
                .optional()?;
            if previous.as_ref() != Some(&digest) {
                delete_note(&tx, &relative_path)?;
                write_note(&tx, &relative_path, &source, &digest)?;
            }
        } else {
            delete_note(&tx, &relative_path)?;
        }
        // Navigate within the same snapshot that was checked against disk.
        let hit = search(&tx, &query, 1, Some(&relative_path))?
            .into_iter()
            .next();
        tx.commit()?;
        Ok(hit)
    })()
    .map_err(exported)
}

fn canonical_vault(vault: &Path) -> Result<PathBuf> {
    let vault = vault.canonicalize().context("Could not open the vault")?;
    ensure!(vault.is_dir(), "Vault is not a directory");
    Ok(vault)
}

fn open(vault: &Path) -> Result<Connection> {
    let mut db = index::open(vault)?;
    db.execute_batch(
        "CREATE TABLE IF NOT EXISTS vault_search_version(version INTEGER NOT NULL);
         CREATE TABLE IF NOT EXISTS vault_search_spans(
            path TEXT PRIMARY KEY, first_id INTEGER NOT NULL, last_id INTEGER NOT NULL);
         CREATE TABLE IF NOT EXISTS vault_search_notes(
            path TEXT PRIMARY KEY, title TEXT NOT NULL, folder TEXT NOT NULL,
            fingerprint TEXT NOT NULL);",
    )?;
    let tx = db.transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
    let version: Option<i64> = tx
        .query_row("SELECT version FROM vault_search_version", [], |r| r.get(0))
        .optional()?;
    if version != Some(SCHEMA_VERSION) {
        tx.execute_batch(
            "DROP TABLE IF EXISTS vault_search_blocks;
             CREATE VIRTUAL TABLE vault_search_blocks USING fts5(
                path UNINDEXED, ordinal UNINDEXED, source_offset UNINDEXED, body,
                tokenize='unicode61 remove_diacritics 2 categories ''L* N* Co So Sk''');
             DELETE FROM vault_search_notes;
             DELETE FROM vault_search_spans;
             DELETE FROM vault_search_version;",
        )?;
        tx.execute(
            "INSERT INTO vault_search_version(version) VALUES (?1)",
            [SCHEMA_VERSION],
        )?;
    }
    tx.commit()?;
    Ok(db)
}

fn fingerprint(source: &str) -> String {
    let mut hasher = DefaultHasher::new();
    source.as_bytes().hash(&mut hasher);
    format!("{:016x}:{}", hasher.finish(), source.len())
}

fn read_note(path: &Path) -> Result<String> {
    String::from_utf8(crate::read_bounded(path, MAX_NOTE)?).context("Note is not UTF-8")
}

/// Follow the same note boundaries as the native catalog, including ancestors.
fn safe_note(vault: &Path, relative: &str) -> Option<PathBuf> {
    let relative = Path::new(relative);
    if relative.as_os_str().is_empty()
        || !relative
            .extension()
            .is_some_and(|ext| ext.eq_ignore_ascii_case("md"))
    {
        return None;
    }
    let mut path = vault.to_path_buf();
    for component in relative.components() {
        let Component::Normal(name) = component else {
            return None;
        };
        if name.to_string_lossy().starts_with('.') || name == "_assets" {
            return None;
        }
        path.push(name);
        let metadata = fs::symlink_metadata(&path).ok()?;
        if metadata.file_type().is_symlink()
            || (metadata.is_dir()
                && path
                    .extension()
                    .is_some_and(|ext| ext.eq_ignore_ascii_case("assets")))
        {
            return None;
        }
    }
    if !path.is_file() || !path.canonicalize().ok()?.starts_with(vault) {
        return None;
    }
    Some(path)
}

fn refresh(vault: &Path, rebuild: bool) -> Result<SearchIndexStatus> {
    let vault = canonical_vault(vault)?;
    let mut db = open(&vault)?;
    let tx = db.transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
    let previous = {
        let mut statement = tx.prepare("SELECT path,fingerprint FROM vault_search_notes")?;
        statement
            .query_map([], |row| {
                Ok((row.get::<_, String>(0)?, row.get::<_, String>(1)?))
            })?
            .collect::<rusqlite::Result<HashMap<_, _>>>()?
    };
    if rebuild {
        tx.execute("DELETE FROM vault_search_blocks", [])?;
        tx.execute("DELETE FROM vault_search_notes", [])?;
        tx.execute("DELETE FROM vault_search_spans", [])?;
    }
    let mut status = SearchIndexStatus {
        indexed_notes: 0,
        updated_notes: 0,
        removed_notes: 0,
        skipped_notes: 0,
    };
    let mut present = HashSet::new();
    for entry in index::markdown_files(&vault) {
        let path = match entry {
            Ok(path) => path,
            Err(_) => {
                status.skipped_notes += 1;
                continue;
            }
        };
        let Some(relative) = path.strip_prefix(&vault)?.to_str() else {
            status.skipped_notes += 1;
            continue;
        };
        let relative = relative.replace(std::path::MAIN_SEPARATOR, "/");
        let Some(path) = safe_note(&vault, &relative) else {
            status.skipped_notes += 1;
            continue;
        };
        let source = match read_note(&path) {
            Ok(source) => source,
            Err(_) => {
                status.skipped_notes += 1;
                continue;
            }
        };
        present.insert(relative.clone());
        let digest = fingerprint(&source);
        if rebuild || previous.get(&relative) != Some(&digest) {
            if !rebuild && previous.contains_key(&relative) {
                delete_note(&tx, &relative)?;
            }
            write_note(&tx, &relative, &source, &digest)?;
            status.updated_notes += 1;
        }
        status.indexed_notes += 1;
    }
    for path in previous.keys().filter(|path| !present.contains(*path)) {
        delete_note(&tx, path)?;
        status.removed_notes += 1;
    }
    tx.commit()?;
    Ok(status)
}

fn delete_note(tx: &Transaction<'_>, path: &str) -> Result<()> {
    // FTS5 does not index UNINDEXED path fields. A full scan per saved note
    // would make a first index quadratic and typing slower as the vault grows.
    let span: Option<(i64, i64)> = tx
        .query_row(
            "SELECT first_id,last_id FROM vault_search_spans WHERE path=?1",
            [path],
            |row| Ok((row.get(0)?, row.get(1)?)),
        )
        .optional()?;
    if let Some((first, last)) = span {
        tx.execute(
            "DELETE FROM vault_search_blocks WHERE rowid BETWEEN ?1 AND ?2 AND path=?3",
            params![first, last, path],
        )?;
        tx.execute("DELETE FROM vault_search_spans WHERE path=?1", [path])?;
    }
    tx.execute("DELETE FROM vault_search_notes WHERE path=?1", [path])?;
    Ok(())
}

fn write_note(tx: &Transaction<'_>, path: &str, source: &str, digest: &str) -> Result<()> {
    let (title, blocks) = extract(source, path);
    let folder = Path::new(path)
        .parent()
        .and_then(Path::to_str)
        .unwrap_or("");
    tx.prepare_cached(
        "INSERT INTO vault_search_notes(path,title,folder,fingerprint) VALUES (?1,?2,?3,?4)",
    )?
    .execute(params![path, title, folder, digest])?;
    let mut insert = tx.prepare_cached(
        "INSERT INTO vault_search_blocks(path,ordinal,source_offset,body) VALUES (?1,?2,?3,?4)",
    )?;
    let mut first = None;
    for (ordinal, block) in blocks.into_iter().enumerate() {
        insert.execute(params![
            path,
            ordinal as i64,
            block.offset as i64,
            block.text
        ])?;
        first.get_or_insert(tx.last_insert_rowid());
    }
    // The writer holds an IMMEDIATE transaction, so this page's rowids are contiguous.
    if let Some(first) = first {
        tx.prepare_cached(
            "INSERT INTO vault_search_spans(path, first_id, last_id) VALUES (?1,?2,?3)",
        )?
        .execute(params![path, first, tx.last_insert_rowid()])?;
    }
    Ok(())
}

fn extract(source: &str, path: &str) -> (String, Vec<SearchBlock>) {
    let doc = Document::from_source(source);
    let body = doc.body();
    let prefix_length = source.len() - body.len();
    let mut line_offsets = Vec::new();
    let mut offset = source[..prefix_length].encode_utf16().count() as u64;
    for line in crate::markdown_ast::source_lines(body) {
        line_offsets.push(offset);
        offset += line.encode_utf16().count() as u64;
    }
    let arena = Arena::new();
    let mut options = Options::default();
    options.extension.table = true;
    options.extension.tasklist = true;
    options.extension.strikethrough = true;
    options.extension.wikilinks_title_after_pipe = true;
    let root = parse_document(&arena, body, &options);
    let mut blocks = Vec::new();
    let mut heading = None;
    for node in root.descendants() {
        let data = node.data.borrow();
        if !matches!(
            data.value,
            NodeValue::Paragraph
                | NodeValue::Heading(_)
                | NodeValue::CodeBlock(_)
                | NodeValue::TableRow(_)
        ) {
            continue;
        }
        let mut text = String::new();
        for child in node.descendants() {
            let child = child.data.borrow();
            match &child.value {
                NodeValue::Text(value) => text.push_str(value),
                NodeValue::Code(code) => text.push_str(&code.literal),
                NodeValue::CodeBlock(code) => text.push_str(&code.literal),
                NodeValue::SoftBreak | NodeValue::LineBreak | NodeValue::TableCell => {
                    text.push(' ')
                }
                _ => {}
            }
        }
        let text = text.split_whitespace().collect::<Vec<_>>().join(" ");
        if text.is_empty() {
            continue;
        }
        if heading.is_none() && matches!(&data.value, NodeValue::Heading(h) if h.level == 1) {
            heading = Some(text.clone());
        }
        let line = data.sourcepos.start.line.saturating_sub(1);
        blocks.push(SearchBlock {
            text,
            offset: line_offsets.get(line).copied().unwrap_or(0),
        });
    }
    let title = heading
        .or_else(|| doc.title().ok().flatten())
        .unwrap_or_else(|| {
            Path::new(path)
                .file_stem()
                .unwrap_or_default()
                .to_string_lossy()
                .into_owned()
        });
    (title, blocks)
}

fn search(
    db: &Connection,
    query: &str,
    limit: u32,
    path: Option<&str>,
) -> Result<Vec<VaultSearchHit>> {
    let query = query.trim();
    if query.is_empty() || limit == 0 {
        return Ok(Vec::new());
    }
    ensure!(
        query.len() <= 4096,
        "Search text is too long (maximum 4096 UTF-8 bytes)"
    );
    let phrase = format!("\"{}\"", query.replace('"', "\"\""));
    // Distinct random markers keep user text (including private-use Unicode)
    // separate from FTS formatting. Only derived excerpts receive these markers.
    let marker = uuid::Uuid::new_v4();
    let start = format!("\u{1f}aether-{marker}-start\u{1f}");
    let end = format!("\u{1f}aether-{marker}-end\u{1f}");
    // A common phrase can hit every paragraph in the vault. Only sort the
    // row identifier and path. Constructing snippets and joining page metadata
    // here would do that expensive work for thousands of discarded rows.
    // Insertion order within each page is paragraph order. Do not apply a
    // global LIMIT before removing duplicate pages.
    let mut ranked = db.prepare(if path.is_some() {
        "SELECT b.rowid, b.path FROM vault_search_blocks b
         WHERE vault_search_blocks MATCH ?1 AND b.path=?2 AND b.rowid BETWEEN
           (SELECT first_id FROM vault_search_spans WHERE path=?2) AND
           (SELECT last_id FROM vault_search_spans WHERE path=?2)
         ORDER BY bm25(vault_search_blocks), b.rowid LIMIT 1"
    } else {
        "SELECT b.rowid, b.path FROM vault_search_blocks b
         WHERE vault_search_blocks MATCH ?1
         ORDER BY bm25(vault_search_blocks), b.path, b.rowid"
    })?;
    let mut rows = if let Some(path) = path {
        ranked.query(params![phrase, path])?
    } else {
        ranked.query([&phrase])?
    };
    let mut detail = db.prepare(
        "SELECT n.title,n.folder,b.source_offset,
                snippet(vault_search_blocks,3,?2,?3,'…',48)
         FROM vault_search_blocks b JOIN vault_search_notes n ON n.path=b.path
         WHERE vault_search_blocks MATCH ?1 AND b.rowid=?4",
    )?;
    let mut hits = Vec::new();
    let mut seen = HashSet::new();
    while let Some(row) = rows.next()? {
        let relative_path: &str = row.get_ref(1)?.as_str()?;
        if seen.contains(relative_path) {
            continue;
        }
        let id: i64 = row.get(0)?;
        let hit = detail.query_row(params![phrase, start, end, id], |row| {
            let marked: String = row.get(3)?;
            let (excerpt, highlights) = excerpt(&marked, &start, &end);
            Ok(VaultSearchHit {
                relative_path: relative_path.to_owned(),
                title: row.get(0)?,
                folder: row.get(1)?,
                paragraph_utf16_offset: row.get::<_, i64>(2)? as u64,
                excerpt,
                highlights,
            })
        })?;
        seen.insert(relative_path.to_owned());
        hits.push(hit);
        if hits.len() >= limit.min(MAX_RESULTS) as usize {
            break;
        }
    }
    Ok(hits)
}

fn excerpt(marked: &str, start: &str, end: &str) -> (String, Vec<SearchHighlight>) {
    let mut text = String::new();
    let mut ranges = Vec::new();
    let mut rest = marked;
    while let Some(at) = rest.find(start) {
        text.push_str(&rest[..at]);
        rest = &rest[at + start.len()..];
        let Some(stop) = rest.find(end) else {
            break;
        };
        let begin = text.encode_utf16().count() as u64;
        text.push_str(&rest[..stop]);
        ranges.push(SearchHighlight {
            start: begin,
            length: rest[..stop].encode_utf16().count() as u64,
        });
        rest = &rest[stop + end.len()..];
    }
    text.push_str(rest);
    // FTS snippets limit words, not characters. Bound long tokens too, with
    // Unicode scalar boundaries and UTF-16-correct clipped highlight ranges.
    let chars: Vec<(usize, u64)> = text
        .char_indices()
        .scan(0, |units, (byte, ch)| {
            let point = (byte, *units);
            *units += ch.len_utf16() as u64;
            Some(point)
        })
        .collect();
    if chars.len() <= 360 {
        return (text, ranges);
    }
    let first = ranges.first().map_or(0, |r| r.start);
    let match_char = chars.partition_point(|(_, units)| *units < first);
    let lower = match_char.saturating_sub(70);
    let upper = (lower + 360).min(chars.len());
    let (low_byte, low_units) = chars[lower];
    let (high_byte, high_units) = chars
        .get(upper)
        .copied()
        .unwrap_or((text.len(), text.encode_utf16().count() as u64));
    let leading = u64::from(lower > 0);
    let cropped = format!(
        "{}{}{}",
        if leading > 0 { "…" } else { "" },
        &text[low_byte..high_byte],
        if upper < chars.len() { "…" } else { "" }
    );
    let ranges = ranges
        .into_iter()
        .filter_map(|range| {
            let begin = range.start.max(low_units);
            let end = (range.start + range.length).min(high_units);
            (end > begin).then_some(SearchHighlight {
                start: begin.saturating_sub(low_units) + leading,
                length: end.saturating_sub(begin),
            })
        })
        .collect();
    (cropped, ranges)
}
