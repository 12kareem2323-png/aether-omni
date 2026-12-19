use aether_core::{
    ClipContext,
    capture_pipeline::{AnalysisStatus, AudioChunk, CapturePipeline},
    import_pipeline::run,
    index,
    markdown_ast::Document,
};
use std::{
    fs,
    io::{Read, Write},
    net::TcpListener,
    path::{Path, PathBuf},
    sync::Arc,
};
use tempfile::{TempDir, tempdir};

fn workspace() -> (TempDir, PathBuf) {
    let temp = tempdir().unwrap();
    let vault = temp.path().join("Vault");
    fs::create_dir(&vault).unwrap();
    (temp, vault)
}

fn import(vault: &Path, path: &Path) -> PathBuf {
    let receipt = run(
        vault,
        "Course/Week 1",
        path.to_str().unwrap(),
        None,
        None,
        None,
    )
    .unwrap();
    assert!(
        receipt.index_warning.is_none(),
        "{:?}",
        receipt.index_warning
    );
    vault.join(&receipt.notes[0])
}

#[test]
fn vector_extension_loads() {
    let (_dir, vault) = workspace();
    let db = index::open(&vault).unwrap();
    let version: String = db
        .query_row("SELECT vec_version()", [], |r| r.get(0))
        .unwrap();
    assert!(version.starts_with("v0.1.9"));
    db.execute(
        "INSERT INTO knowledge_vectors(embedding) VALUES(zeroblob(1536))",
        [],
    )
    .unwrap();
}

#[test]
fn source_round_trip_preserves_bom_comments_unicode_and_line_endings() {
    for eol in ["\n", "\r\n"] {
        let raw = format!(
            "\u{feff}---{eol}# order matters{eol}title: 'Café 🖊️'{eol}---{eol}# Heading{eol}Text **here**"
        );
        let doc = Document::parse(&raw).unwrap();
        assert_eq!(doc.serialize().as_bytes(), raw.as_bytes());
        assert_eq!(doc.title().unwrap().as_deref(), Some("Café 🖊️"));
        assert_eq!(doc.replace_body(doc.body()), raw);
        assert!(doc.plain_text().contains("Heading"));
    }
    let rule = "---\nAn ordinary horizontal rule";
    assert_eq!(Document::parse(rule).unwrap().body(), rule);
}

#[test]
fn busy_or_closed_analysis_never_interrupts_recording() {
    let (mut pipeline, reader) = CapturePipeline::new(Vec::new(), 1, 1).unwrap();
    let push = |p: &mut CapturePipeline<Vec<u8>>, frame| {
        p.record(AudioChunk {
            first_frame: frame,
            samples: Arc::from([42i16]),
        })
        .unwrap()
    };
    assert_eq!(push(&mut pipeline, 0), AnalysisStatus::Queued);
    assert_eq!(push(&mut pipeline, 1), AnalysisStatus::Behind);
    drop(reader);
    assert_eq!(push(&mut pipeline, 2), AnalysisStatus::Stopped);
    assert!(
        pipeline
            .record(AudioChunk {
                first_frame: 8,
                samples: Arc::from([1i16])
            })
            .is_err()
    );
    assert_eq!(pipeline.finish().unwrap(), vec![42, 0, 42, 0, 42, 0]);
}

#[test]
fn partial_sink_failure_requires_a_new_segment() {
    struct Failed(bool);
    impl Write for Failed {
        fn write(&mut self, _: &[u8]) -> std::io::Result<usize> {
            if self.0 {
                return Err(std::io::Error::other("full disk"));
            }
            self.0 = true;
            Ok(1)
        }
        fn flush(&mut self) -> std::io::Result<()> {
            Ok(())
        }
    }
    let (mut p, _) = CapturePipeline::new(Failed(false), 1, 1).unwrap();
    let chunk = AudioChunk {
        first_frame: 0,
        samples: Arc::from([1i16]),
    };
    assert!(p.record(chunk.clone()).is_err());
    assert!(p.record(chunk).is_err());
    assert!(p.finish().is_err());
}

#[test]
fn craft_textbundle_preserves_bytes_and_links_after_reindex() {
    let (dir, vault) = workspace();
    let package = dir.path().join("Week 1.textbundle");
    fs::create_dir_all(package.join("assets")).unwrap();
    let md = "---\r\ntitle: Mechanics\r\n---\r\n# Flywheel\r\n![drawing](assets/figure.png)\r\n";
    fs::write(package.join("text.markdown"), md).unwrap();
    fs::write(package.join("assets/figure.png"), [6, 7, 8]).unwrap();
    let path = import(&vault, &package);
    assert_eq!(fs::read(&path).unwrap(), md.as_bytes());
    assert_eq!(
        fs::read(path.parent().unwrap().join("assets/figure.png")).unwrap(),
        [6, 7, 8]
    );
    let old = index::search(&vault, "Flywheel").unwrap();
    assert_eq!(old.len(), 1);
    fs::remove_file(vault.join(".aether/index.sqlite")).unwrap();
    assert_eq!(index::index_tree(&vault, &vault, true).unwrap(), 1);
    assert_eq!(index::search(&vault, "Flywheel").unwrap(), old);
}

fn zip_export(path: &Path, members: &[(&str, &str)]) {
    let mut file = zip::ZipWriter::new(fs::File::create(path).unwrap());
    for (name, body) in members {
        file.start_file(*name, zip::write::SimpleFileOptions::default())
            .unwrap();
        file.write_all(body.as_bytes()).unwrap();
    }
    file.finish().unwrap();
}

#[test]
fn craft_zip_preserves_nested_pages_and_handles_repeated_drops() {
    let (dir, vault) = workspace();
    let path = dir.path().join("Craft.zip");
    zip_export(
        &path,
        &[
            ("Course.md", "[Topic](Course/Topic.md)"),
            ("Course/Topic.md", "# Acceleration"),
        ],
    );
    let first = import(&vault, &path);
    let second = import(&vault, &path);
    assert_ne!(first, second);
    assert_eq!(index::search(&vault, "Acceleration").unwrap().len(), 2);
    let result = run(
        &vault,
        "../elsewhere",
        path.to_str().unwrap(),
        None,
        None,
        None,
    );
    assert!(result.is_err());
}

#[test]
fn incomplete_archive_is_never_published() {
    let (dir, vault) = workspace();
    let path = dir.path().join("bad.zip");
    zip_export(&path, &[("first.md", "hello"), ("../outside.md", "bad")]);
    assert!(run(&vault, "", path.to_str().unwrap(), None, None, None).is_err());
    assert_eq!(fs::read_dir(&vault).unwrap().count(), 0);
    assert!(!dir.path().join("outside.md").exists());
}

#[test]
fn image_is_searchable_by_recognized_text_and_preserves_source() {
    let (dir, vault) = workspace();
    let path = dir.path().join("Diagram.png");
    let png = include_bytes!("fixtures/diagram.png");
    fs::write(&path, png).unwrap();
    let clip = ClipContext {
        session_id: "class".into(),
        elapsed_ms: 2538000,
    };
    let result = run(
        &vault,
        "Lab",
        path.to_str().unwrap(),
        Some(&clip),
        None,
        Some("angular velocity"),
    )
    .unwrap();
    assert!(result.index_warning.is_none());
    let note = vault.join(&result.notes[0]);
    assert_eq!(
        fs::read(note.parent().unwrap().join("_assets/original.png")).unwrap(),
        png
    );
    assert!(fs::read_to_string(note).unwrap().contains("2538000"));
    assert_eq!(
        index::search(&vault, "angular velocity").unwrap(),
        result.notes
    );
}

#[test]
fn imports_pdf_text_and_original() {
    let (dir, vault) = workspace();
    let source = dir.path().join("Lecture.pdf");
    let bytes = include_bytes!("fixtures/lecture.pdf");
    fs::write(&source, bytes).unwrap();
    let path = import(&vault, &source);
    assert!(fs::read_to_string(&path).unwrap().contains("Torque"));
    let assets = path.parent().unwrap().join("_assets");
    assert_eq!(fs::read(assets.join("original.pdf")).unwrap(), bytes);
    let mapping: serde_json::Value =
        serde_json::from_slice(&fs::read(assets.join("page-map.json")).unwrap()).unwrap();
    let first = &mapping["pages"][0];
    assert_eq!(first["page"], 1);
    assert_eq!(first["ocr"], false);
    let note = fs::read_to_string(&path).unwrap();
    let start = first["start"].as_u64().unwrap() as usize;
    let end = first["end"].as_u64().unwrap() as usize;
    assert!(note[start..end].contains("Torque"));
    assert!(!note[start..end].contains("Original PDF"));
    let images: Vec<_> = fs::read_dir(assets.join("images")).unwrap().collect();
    assert!(!images.is_empty(), "PDF contains an embedded raster");
    assert_eq!(index::search(&vault, "Torque").unwrap().len(), 1);
}

#[test]
fn browser_drop_fetches_html_and_keeps_timestamp_and_absolute_links() {
    let (_dir, vault) = workspace();
    let server = TcpListener::bind("127.0.0.1:0").unwrap();
    let url = format!("http://{}/class/page", server.local_addr().unwrap());
    let thread = std::thread::spawn(move || {
        let (mut client, _) = server.accept().unwrap();
        let mut request = [0; 2048];
        assert!(client.read(&mut request).unwrap() > 0);
        let body = "<html><body><h1>Rotational inertia</h1><p>Measurement <a href='graph'>example</a></p><script>hiddenword</script></body></html>";
        write!(client,"HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",body.len(),body).unwrap();
    });
    let ctx = ClipContext {
        session_id: "math".into(),
        elapsed_ms: 300000,
    };
    let receipt = run(&vault, "", &url, Some(&ctx), None, None).unwrap();
    thread.join().unwrap();
    let note = fs::read_to_string(vault.join(&receipt.notes[0])).unwrap();
    assert!(note.contains("/class/graph"));
    assert!(note.contains("300000"));
    assert!(!note.contains("hiddenword"));
    assert_eq!(index::search(&vault, "inertia").unwrap().len(), 1);
}

#[test]
fn browser_selection_is_importable_without_network() {
    let (_dir, vault) = workspace();
    let receipt = run(
        &vault,
        "",
        "https://example.invalid/lecture",
        None,
        Some("<h1>Elasticity</h1><p>Recoverable strain</p>"),
        None,
    )
    .unwrap();
    assert_eq!(index::search(&vault, "strain").unwrap(), receipt.notes);
}

#[test]
fn cache_failure_returns_saved_note_and_rebuild_recovers_it() {
    let (dir, vault) = workspace();
    let path = dir.path().join("Lesson.md");
    fs::write(&path, "# Pendulum").unwrap();
    fs::write(vault.join(".aether"), "occupied").unwrap();
    let receipt = run(&vault, "", path.to_str().unwrap(), None, None, None).unwrap();
    assert!(receipt.index_warning.is_some());
    assert!(vault.join(&receipt.notes[0]).exists());
    fs::remove_file(vault.join(".aether")).unwrap();
    index::index_tree(&vault, &vault, true).unwrap();
    assert_eq!(index::search(&vault, "pendulum").unwrap(), receipt.notes);
}

#[test]
fn slide_gate_uses_last_saved_frame_and_the_session_clock() {
    use aether_core::capture_pipeline::SlideGate;
    let mut gate = SlideGate::new(10).unwrap();
    assert!(gate.accept(0, [0; 64]).unwrap());
    assert!(!gate.accept(1000, [6; 64]).unwrap());
    assert!(gate.accept(2000, [12; 64]).unwrap());
    assert!(gate.accept(1500, [255; 64]).is_err());
}
