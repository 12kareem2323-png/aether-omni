//! One synchronous import entry point for native worker queues and the desktop CLI.
use crate::{ClipContext, ImportReceipt, MAX_FILE, index, read_bounded};
use anyhow::{Context, Result, bail, ensure};
use serde::Serialize;
use std::{
    fs,
    io::Read,
    path::{Component, Path, PathBuf},
    process::Command,
    time::Duration,
};
use tempfile::Builder;
use ureq::ResponseExt;
use url::Url;
use uuid::Uuid;
use walkdir::WalkDir;

const MAX_PACKAGE: u64 = 256 * 1024 * 1024;
const MAX_ENTRIES: usize = 4096;

#[derive(Serialize)]
struct Header<'a> {
    aether_id: String,
    title: &'a str,
    import_kind: &'a str,
    source: &'a str,
    #[serde(skip_serializing_if = "Option::is_none")]
    lecture: Option<&'a ClipContext>,
}

fn note(
    root: &Path,
    title: &str,
    kind: &str,
    source: &str,
    body: &str,
    lecture: Option<&ClipContext>,
) -> Result<PathBuf> {
    let header = serde_yml::to_string(&Header {
        aether_id: Uuid::new_v4().to_string(),
        title,
        import_kind: kind,
        source,
        lecture,
    })?;
    let file = root.join("Note.md");
    fs::write(
        &file,
        format!("---\n{}\n---\n\n{}\n", header.trim_end(), body.trim_end()),
    )?;
    Ok(file)
}

fn check_component(value: &str) -> Result<()> {
    let stem = value.split('.').next().unwrap_or("").to_ascii_uppercase();
    let device = matches!(stem.as_str(), "CON" | "PRN" | "AUX" | "NUL")
        || (stem.len() == 4
            && (stem.starts_with("COM") || stem.starts_with("LPT"))
            && stem.as_bytes()[3].is_ascii_digit());
    ensure!(
        !value.is_empty()
            && !value.starts_with('.')
            && !value.ends_with([' ', '.'])
            && !value.contains(['/', '\\', ':', '*', '?', '"', '<', '>', '|'])
            && !value.chars().any(char::is_control)
            && !device,
        "Unsupported or reserved path component: {value:?}"
    );
    Ok(())
}

fn portable_path(path: &Path) -> Result<()> {
    ensure!(!path.as_os_str().is_empty(), "Empty package entry");
    for component in path.components() {
        let Component::Normal(part) = component else {
            bail!("Expected a relative path: {path:?}")
        };
        check_component(part.to_str().context("Path must be Unicode")?)?;
    }
    Ok(())
}

fn write_member(
    root: &Path,
    relative: &Path,
    mut reader: impl Read,
    remaining: &mut u64,
) -> Result<()> {
    portable_path(relative)?;
    let path = root.join(relative);
    fs::create_dir_all(path.parent().context("Missing parent")?)?;
    let mut target = fs::File::create_new(path)?;
    let limit = (*remaining).min(MAX_FILE);
    let size = std::io::copy(&mut reader.by_ref().take(limit + 1), &mut target)?;
    ensure!(size <= limit, "Export exceeds the import size limit");
    *remaining -= size;
    Ok(())
}

fn copy_craft(source: &Path, root: &Path) -> Result<Vec<PathBuf>> {
    let mut remaining = MAX_PACKAGE;
    let mut notes = Vec::new();
    let mut record = |relative: &Path| {
        if relative
            .extension()
            .is_some_and(|e| e.eq_ignore_ascii_case("md"))
        {
            notes.push(root.join(relative));
        }
    };
    if source.is_dir() {
        ensure!(
            source.join("text.md").is_file() || source.join("text.markdown").is_file(),
            "Expected a Craft Markdown TextBundle with text.md or text.markdown"
        );
        for (i, item) in WalkDir::new(source).min_depth(1).into_iter().enumerate() {
            ensure!(i < MAX_ENTRIES, "Too many package entries");
            let item = item?;
            let original = item.path().strip_prefix(source)?;
            if original.file_name().is_some_and(|n| n == ".DS_Store") {
                continue;
            }
            portable_path(original)?;
            ensure!(
                !item.file_type().is_symlink(),
                "Linked package members cannot be copied"
            );
            if item.file_type().is_dir() {
                continue;
            }
            ensure!(item.file_type().is_file(), "Unsupported package member");
            let relative = if original == Path::new("text.markdown") {
                Path::new("text.md")
            } else {
                original
            };
            write_member(root, relative, fs::File::open(item.path())?, &mut remaining)?;
            record(relative);
        }
    } else {
        let file = fs::File::open(source)?;
        ensure!(
            file.metadata()?.len() <= MAX_PACKAGE,
            "Export ZIP exceeds the size limit"
        );
        let mut zip = zip::ZipArchive::new(file)?;
        ensure!(zip.len() <= MAX_ENTRIES, "Too many ZIP entries");
        for i in 0..zip.len() {
            let mut entry = zip.by_index(i)?;
            let raw = PathBuf::from(entry.name());
            if raw.starts_with("__MACOSX") || raw.file_name().is_some_and(|n| n == ".DS_Store") {
                continue;
            }
            portable_path(&raw)?;
            ensure!(!entry.is_symlink(), "ZIP contains a symbolic link");
            if entry.is_dir() {
                continue;
            }
            let relative = if raw.file_name().is_some_and(|n| n == "text.markdown") {
                raw.with_file_name("text.md")
            } else {
                raw
            };
            write_member(root, &relative, &mut entry, &mut remaining)?;
            record(&relative);
        }
    }
    ensure!(
        !notes.is_empty(),
        "Export has no Markdown documents. Use Craft's Markdown or TextBundle export"
    );
    notes.sort();
    for path in &notes {
        String::from_utf8(read_bounded(path, MAX_FILE)?)
            .context("Export contains non-UTF-8 Markdown")?;
    }
    Ok(notes)
}

fn pdf(
    root: &Path,
    title: &str,
    source: &str,
    bytes: &[u8],
    recognized_text: Option<&str>,
    clip: Option<&ClipContext>,
) -> Result<PathBuf> {
    let info = pdf_inspector::detect_pdf_type_mem(bytes)?;
    ensure!(
        info.page_count <= 2000,
        "PDF exceeds the 2,000-page desktop import limit"
    );
    let doc =
        unpdf::parse_bytes_with_options(bytes, unpdf::ParseOptions::new().with_resources(true))?;
    let assets = root.join("_assets");
    fs::create_dir(&assets)?;
    fs::write(assets.join("original.pdf"), bytes)?;
    let images = assets.join("images");
    fs::create_dir(&images)?;
    let mut remaining = MAX_PACKAGE;
    for (id, item) in doc.resources().filter(|(_, r)| r.is_image()) {
        check_component(id)?;
        write_member(&images, Path::new(id), item.data.as_slice(), &mut remaining)?;
    }
    let options = unpdf::RenderOptions::new()
        .with_frontmatter(false)
        .with_image_prefix("_assets/images/");
    let original = crate::pdf_pages::hash(bytes);
    let marked = unpdf::render::to_markdown(
        &doc,
        &options
            .clone()
            .with_page_markers(unpdf::PageMarkerStyle::Comment),
    )?;
    let (md, mut locations) =
        match crate::pdf_pages::annotate(&marked, info.page_count, &original, recognized_text) {
            Some(val) => val,
            None => (unpdf::render::to_markdown(&doc, &options)?, vec![]),
        };
    let body = format!(
        "{}\n\n[Original PDF](_assets/original.pdf) · {} pages · {:?}\n",
        md.trim(),
        info.page_count,
        info.pdf_type
    );
    let path = note(
        root,
        info.title.as_deref().unwrap_or(title),
        "pdf",
        source,
        &body,
        clip,
    )?;
    if !locations.is_empty() {
        let written = fs::read_to_string(&path)?;
        let body_start = written.len()
            - crate::markdown_ast::Document::from_source(&written)
                .body()
                .len();
        let start = body_start + written[body_start..].strip_prefix('\n').is_some() as usize;
        ensure!(
            written[start..].starts_with(md.trim()),
            "Unexpected PDF note prefix"
        );
        for loc in &mut locations {
            loc.start += start;
            loc.end += start;
        }
        let map = crate::pdf_pages::PageMap {
            version: 1,
            note_sha256: crate::pdf_pages::hash(written.as_bytes()),
            original_sha256: &original,
            pages: &locations,
        };
        fs::write(assets.join("page-map.json"), serde_json::to_vec(&map)?)?;
    }
    Ok(path)
}

fn image(
    root: &Path,
    title: &str,
    source: &str,
    bytes: &[u8],
    ocr: Option<&str>,
    clip: Option<&ClipContext>,
) -> Result<PathBuf> {
    use std::fmt::Write as _;
    let mime = unpdf::Resource::detect_mime_type(bytes).context("Unrecognized image format")?;
    let ext = match mime {
        "image/png" => "png",
        "image/jpeg" => "jpg",
        "image/webp" => "webp",
        "image/gif" => "gif",
        "image/tiff" => "tif",
        "image/bmp" => "bmp",
        _ => bail!("Unsupported image type {mime}"),
    };
    let name = format!("_assets/original.{ext}");
    fs::create_dir(root.join("_assets"))?;
    let asset = root.join(&name);
    fs::write(&asset, bytes)?;
    let mut body = format!("![Imported image]({name})\n");
    let text = if let Some(text) = ocr {
        Some(text.to_owned())
    } else {
        Command::new("tesseract")
            .arg(&asset)
            .args(["stdout", "-l", "eng"])
            .output()
            .ok()
            .filter(|o| o.status.success())
            .and_then(|o| String::from_utf8(o.stdout).ok())
    };
    if let Some(found) = text.filter(|s| !s.trim().is_empty()) {
        writeln!(body, "\n## Recognized text\n\n{}", found.trim())?;
    } else {
        body.push_str("\nText recognition unavailable or no legible text found.\n");
    }
    note(root, title, "image", source, &body, clip)
}

fn parse_web_url(source: &str) -> Result<Url> {
    let url = Url::parse(source)?;
    ensure!(
        matches!(url.scheme(), "http" | "https")
            && url.host().is_some()
            && url.username().is_empty()
            && url.password().is_none(),
        "Expected a credential-free HTTP(S) URL"
    );
    Ok(url)
}

fn web(
    root: &Path,
    source: &str,
    snapshot: Option<&str>,
    clip: Option<&ClipContext>,
) -> Result<PathBuf> {
    use comrak::{Arena, Options, format_commonmark, nodes::NodeValue, parse_document};
    let mut url = parse_web_url(source)?;
    let markup = if let Some(html) = snapshot {
        ensure!(
            html.len() <= 8 * 1024 * 1024,
            "Browser selection exceeds 8 MiB"
        );
        html.to_owned()
    } else {
        let config = ureq::Agent::config_builder()
            .timeout_global(Some(Duration::from_secs(25)))
            .build();
        let mut response = ureq::Agent::new_with_config(config)
            .get(url.as_str())
            .call()?;
        url = parse_web_url(&response.get_uri().to_string())?;
        let mime = response
            .headers()
            .get("content-type")
            .and_then(|v| v.to_str().ok())
            .unwrap_or("")
            .split(';')
            .next()
            .unwrap_or("")
            .trim();
        ensure!(
            mime.eq_ignore_ascii_case("text/html")
                || mime.eq_ignore_ascii_case("application/xhtml+xml"),
            "URL did not return HTML"
        );
        response
            .body_mut()
            .with_config()
            .limit(8 * 1024 * 1024)
            .read_to_string()?
    };
    let converter = htmd::HtmlToMarkdown::builder()
        .skip_tags(vec![
            "head", "script", "style", "iframe", "form", "noscript",
        ])
        .build();
    let markdown = converter.convert(markup.as_str())?;
    let arena = Arena::new();
    let options = Options::default();
    let tree = parse_document(&arena, &markdown, &options);
    for node in tree.descendants() {
        let mut d = node.data.borrow_mut();
        if let NodeValue::Link(link) | NodeValue::Image(link) = &mut d.value {
            link.url = url
                .join(&link.url)
                .ok()
                .filter(|u| matches!(u.scheme(), "http" | "https" | "mailto"))
                .map(|u| u.to_string())
                .unwrap_or_default();
        }
    }
    let mut body = String::new();
    format_commonmark(tree, &options, &mut body)?;
    ensure!(!body.trim().is_empty(), "Page contains no readable content");
    let title = body
        .lines()
        .find_map(|l| l.strip_prefix("# "))
        .unwrap_or_else(|| url.host_str().unwrap_or("Web clip"))
        .to_owned();
    body.push_str(&format!("\n[Original page](<{}>)\n", url.as_str()));
    note(root, &title, "web", url.as_str(), &body, clip)
}

pub fn run(
    vault: &Path,
    folder: &str,
    source: &str,
    clip: Option<&ClipContext>,
    rendered_html: Option<&str>,
    recognized_text: Option<&str>,
) -> Result<ImportReceipt> {
    let vault = vault
        .canonicalize()
        .context("Choose an existing vault directory")?;
    ensure!(vault.is_dir(), "Vault must be a directory");
    let mut destination = vault.clone();
    if !folder.is_empty() && folder != "." {
        portable_path(Path::new(folder))?;
        for part in Path::new(folder).components() {
            ensure!(
                part.as_os_str() != "_assets",
                "Choose a note folder outside _assets"
            );
            destination.push(part);
            ensure!(!destination.is_symlink(), "Destination contains a symlink");
        }
    }
    fs::create_dir_all(&destination)?;
    ensure!(
        destination.canonicalize()?.starts_with(&vault),
        "Destination outside vault"
    );
    let stage = Builder::new()
        .prefix(".aether-import-")
        .tempdir_in(&destination)?;
    let is_web = source
        .get(..7)
        .is_some_and(|s| s.eq_ignore_ascii_case("http://"))
        || source
            .get(..8)
            .is_some_and(|s| s.eq_ignore_ascii_case("https://"));
    let (label, notes) = if is_web {
        (
            "Web clip".to_owned(),
            vec![web(stage.path(), source, rendered_html, clip)?],
        )
    } else {
        let path = Path::new(source).canonicalize()?;
        let filename = path
            .file_name()
            .and_then(|n| n.to_str())
            .context("Missing Unicode filename")?;
        let title = path
            .file_stem()
            .and_then(|s| s.to_str())
            .unwrap_or("Import");
        let ext = path
            .extension()
            .and_then(|s| s.to_str())
            .unwrap_or("")
            .to_ascii_lowercase();
        let files = if path.is_dir() || matches!(ext.as_str(), "zip" | "textpack") {
            ensure!(
                !destination.starts_with(&path),
                "Choose a destination outside the source package"
            );
            copy_craft(&path, stage.path())?
        } else {
            let bytes = read_bounded(&path, MAX_FILE)?;
            let main = match ext.as_str() {
                "pdf" => pdf(stage.path(), title, filename, &bytes, recognized_text, clip)?,
                "png" | "jpg" | "jpeg" | "webp" | "gif" | "tif" | "tiff" | "bmp" => {
                    image(stage.path(), title, filename, &bytes, recognized_text, clip)?
                }
                "md" | "markdown" => {
                    let p = stage.path().join("Note.md");
                    std::str::from_utf8(&bytes)?;
                    fs::write(&p, bytes)?;
                    p
                }
                _ => bail!(
                    "Use PDF, image, Markdown, a Craft Markdown export ZIP/TextBundle, or a web URL"
                ),
            };
            vec![main]
        };
        (title.to_owned(), files)
    };
    let slug: String = label
        .chars()
        .take(55)
        .map(|c| {
            if c.is_alphanumeric() || c == '-' {
                c
            } else {
                '_'
            }
        })
        .collect();
    let bundle = destination.join(format!("{}-{}", slug, Uuid::new_v4()));
    let relative_notes = notes
        .iter()
        .map(|p| {
            Ok(bundle
                .join(p.strip_prefix(stage.path())?)
                .strip_prefix(&vault)?
                .to_string_lossy()
                .replace(std::path::MAIN_SEPARATOR, "/"))
        })
        .collect::<Result<Vec<_>>>()?;
    fs::rename(stage.path(), &bundle).context("Publishing import into destination folder")?;
    // A cache failure after publication must never invite the user to import a second copy.
    let index_warning = index::index_tree(&vault, &bundle, false)
        .err()
        .map(|e| format!("Notes saved. Rebuild the search index: {e:#}"));
    Ok(ImportReceipt {
        notes: relative_notes,
        index_warning,
    })
}
