use anyhow::{Result, ensure};
use std::{fs::File, io::Read, path::Path};
pub mod capture_pipeline;
pub mod checklist;
#[path = "ImportPipeline.rs"]
pub mod import_pipeline;
pub mod index;
pub mod markdown_ast;
mod page_arrangement;
pub mod page_search;
mod pdf_pages;
mod study_page;
pub mod vault_search;

pub(crate) const MAX_FILE: u64 = 64 * 1024 * 1024;

pub(crate) fn read_bounded(path: &Path, limit: u64) -> Result<Vec<u8>> {
    let file = File::open(path)?;
    let meta = file.metadata()?;
    ensure!(
        meta.is_file() && meta.len() <= limit,
        "Expected a regular file within the import size limit"
    );
    let mut data = Vec::with_capacity(meta.len() as usize);
    file.take(limit + 1).read_to_end(&mut data)?;
    ensure!(data.len() as u64 <= limit, "File grew past the size limit");
    Ok(data)
}

#[derive(Debug, Clone, uniffi::Record, serde::Serialize)]
pub struct ClipContext {
    pub session_id: String,
    pub elapsed_ms: u64,
}

#[derive(Debug, uniffi::Record, serde::Serialize)]
pub struct ImportReceipt {
    pub notes: Vec<String>,
    pub index_warning: Option<String>,
}

#[derive(Debug, thiserror::Error, uniffi::Error)]
pub enum ImportError {
    #[error("{detail}")]
    Failed { detail: String },
}

/// Native clients call this blocking operation on a worker with active file grants.
#[uniffi::export]
pub fn import_drop(
    vault: String,
    folder: String,
    source: String,
    lecture: Option<ClipContext>,
    rendered_html: Option<String>,
    recognized_text: Option<String>,
) -> Result<ImportReceipt, ImportError> {
    import_pipeline::run(
        Path::new(&vault),
        &folder,
        &source,
        lecture.as_ref(),
        rendered_html.as_deref(),
        recognized_text.as_deref(),
    )
    .map_err(|e| ImportError::Failed {
        detail: format!("{e:#}"),
    })
}

uniffi::setup_scaffolding!();
