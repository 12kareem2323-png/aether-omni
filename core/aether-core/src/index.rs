use crate::markdown_ast::Document;
use anyhow::{Context, Result, ensure};
use rusqlite::{Connection, ffi, params};
use std::{
    ffi::{c_char, c_int},
    fs,
    path::{Path, PathBuf},
    sync::OnceLock,
    time::Duration,
};
use walkdir::WalkDir;

type Entry = unsafe extern "C" fn(
    *mut ffi::sqlite3,
    *mut *mut c_char,
    *const ffi::sqlite3_api_routines,
) -> c_int;
static VEC: OnceLock<c_int> = OnceLock::new();

pub fn open(vault: &Path) -> Result<Connection> {
    ensure!(vault.is_dir(), "Vault is not an existing directory");
    // sqlite-vec exports SQLite's documented extension entry point. Its Rust crate
    // erases the parameter types. Keep the ABI cast here, once per process.
    let rc = VEC.get_or_init(|| unsafe {
        let init =
            std::mem::transmute::<*const (), Entry>(sqlite_vec::sqlite3_vec_init as *const ());
        ffi::sqlite3_auto_extension(Some(init))
    });
    ensure!(*rc == ffi::SQLITE_OK, "Could not register sqlite-vec");
    let dir = vault.join(".aether");
    ensure!(!dir.is_symlink(), "Cache directory is a symbolic link");
    fs::create_dir_all(&dir)?;
    ensure!(
        dir.canonicalize()?.starts_with(vault.canonicalize()?),
        "Cache outside vault"
    );
    let path = dir.join("index.sqlite");
    for suffix in ["", "-wal", "-shm", "-journal"] {
        let file = dir.join(format!("index.sqlite{suffix}"));
        ensure!(!file.is_symlink(), "Cache file is a symbolic link");
    }
    let db = Connection::open(path)?;
    db.busy_timeout(Duration::from_secs(10))?;
    db.execute_batch("PRAGMA journal_mode=WAL; PRAGMA foreign_keys=ON;
        CREATE VIRTUAL TABLE IF NOT EXISTS note_search USING fts5(path UNINDEXED,title,body,tokenize='unicode61');
        CREATE VIRTUAL TABLE IF NOT EXISTS knowledge_vectors USING vec0(embedding float[384]);")?;
    Ok(db)
}

pub(crate) fn markdown_files(root: &Path) -> impl Iterator<Item = Result<PathBuf>> + '_ {
    WalkDir::new(root)
        .into_iter()
        .filter_entry(|entry| {
            entry.depth() == 0
                || !(entry.file_type().is_symlink()
                    || entry.file_name().to_string_lossy().starts_with('.')
                    || entry.file_name() == "_assets"
                    || (entry.file_type().is_dir()
                        && entry
                            .path()
                            .extension()
                            .is_some_and(|ext| ext.eq_ignore_ascii_case("assets"))))
        })
        .filter_map(|entry| match entry {
            Err(e) => Some(Err(e.into())),
            Ok(e)
                if e.file_type().is_file()
                    && e.path()
                        .extension()
                        .is_some_and(|ext| ext.eq_ignore_ascii_case("md")) =>
            {
                Some(Ok(e.into_path()))
            }
            _ => None,
        })
}

pub fn index_tree(vault: &Path, root: &Path, rebuild: bool) -> Result<usize> {
    let mut db = open(vault)?;
    let tx = db.transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
    if rebuild {
        tx.execute("DELETE FROM note_search", [])?;
    }
    let mut count = 0;
    for entry in markdown_files(root) {
        let path = entry?;
        let relative = path
            .strip_prefix(vault)?
            .to_str()
            .context("Non-Unicode path")?
            .replace(std::path::MAIN_SEPARATOR, "/");
        let bytes = crate::read_bounded(&path, crate::MAX_FILE)?;
        let doc = Document::parse(std::str::from_utf8(&bytes)?)?;
        let title = doc.title().ok().flatten().unwrap_or_else(|| {
            path.file_stem()
                .unwrap_or_default()
                .to_string_lossy()
                .into_owned()
        });
        tx.execute("DELETE FROM note_search WHERE path=?1", [&relative])?;
        tx.execute(
            "INSERT INTO note_search(path,title,body) VALUES (?1,?2,?3)",
            params![relative, title, doc.plain_text()],
        )?;
        count += 1;
    }
    tx.commit()?;
    Ok(count)
}

pub fn search(vault: &Path, term: &str) -> Result<Vec<String>> {
    let db = open(vault)?;
    let query = format!("\"{}\"", term.replace('"', "\"\""));
    let mut stmt = db.prepare(
        "SELECT path FROM note_search WHERE note_search MATCH ?1 ORDER BY rank,path LIMIT 100",
    )?;
    Ok(stmt
        .query_map([query], |row| row.get(0))?
        .collect::<rusqlite::Result<Vec<_>>>()?)
}
