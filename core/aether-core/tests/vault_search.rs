use aether_core::vault_search::{
    VaultSearchHit, refresh_vault_search, resolve_vault_search_hit, search_vault,
};
use std::{fs, path::Path};
use tempfile::tempdir;

#[test]
fn excerpts_are_limited_by_distinct_notes_with_stable_ties() {
    let dir = tempdir().unwrap();
    let v = dir.path();
    let root = v.to_str().unwrap().to_owned();
    let repeated = "Velocity 🛒 trolley.\n\n".repeat(450);
    for i in (0..115).rev() {
        write(
            v,
            &format!("Lab/{i:03}.md"),
            if i == 0 {
                &repeated
            } else {
                "Velocity 🛒 trolley.\n"
            },
        );
    }
    refresh(v);
    for limit in [1, 2, 40, 110, u32::MAX] {
        let hits = search_vault(root.clone(), "velocity".into(), limit).unwrap();
        assert_eq!(hits.len(), limit.min(100) as usize);
        for (i, hit) in hits.iter().enumerate() {
            assert_eq!(hit.relative_path, format!("Lab/{i:03}.md"));
            assert_eq!(hit.paragraph_utf16_offset, 0);
            assert_eq!(highlighted(hit), ["Velocity"]);
        }
    }
    // A later insert gets a higher rowid. Equal scores still sort by name
    // across pages and by source order within each page.
    write(v, "Lab/000.md", format!("# Header\n\n{repeated}"));
    refresh(v);
    let first = search_vault(root, "velocity".into(), 2).unwrap();
    assert_eq!(first[0].relative_path, "Lab/000.md");
    assert_eq!(first[0].paragraph_utf16_offset, 10);
    assert_eq!(first[1].relative_path, "Lab/001.md");
}

#[test]
fn selected_hits_preserve_ranked_offsets_across_note_span_changes() {
    let dir = tempdir().unwrap();
    let v = dir.path();
    let root = v.to_str().unwrap().to_owned();
    for i in 0..41 {
        let mut body = format!("# Lesson {i} 🛒\r\n\r\n");
        for j in 0..(i % 8 + 1) {
            body.push_str(&format!("Section {j} force in motion\n\n"));
        }
        body.push_str("Force force force.\n");
        write(v, &format!("notes/{i}.md"), body);
    }
    refresh_vault_search(root.clone(), false).unwrap();
    for _ in 0..2 {
        let ranked = search_vault(root.clone(), "force".into(), 100).unwrap();
        assert_eq!(ranked.len(), 41);
        for original in ranked {
            let hit = resolve_vault_search_hit(
                root.clone(),
                original.relative_path.clone(),
                "force".into(),
            )
            .unwrap()
            .unwrap();
            assert_eq!(original.relative_path, hit.relative_path);
            assert_eq!(original.paragraph_utf16_offset, hit.paragraph_utf16_offset);
            assert_eq!(original.excerpt, hit.excerpt);
            assert_eq!(highlighted(&original), highlighted(&hit));
        }
        let prior = "notes/21.md".to_owned();
        write(
            v,
            &prior,
            "# Longer note title 🛒\r\n\r\nAnother paragraph.\r\n\r\nForce measured.",
        );
        let hit = resolve_vault_search_hit(root.clone(), prior, "force".into())
            .unwrap()
            .unwrap();
        assert_eq!(
            hit.paragraph_utf16_offset,
            "# Longer note title 🛒\r\n\r\nAnother paragraph.\r\n\r\n"
                .encode_utf16()
                .count() as u64
        );
    }
}

fn write(vault: &Path, path: &str, source: impl AsRef<[u8]>) {
    let file = vault.join(path);
    fs::create_dir_all(file.parent().unwrap()).unwrap();
    fs::write(file, source).unwrap();
}

fn refresh(vault: &Path) -> aether_core::vault_search::SearchIndexStatus {
    refresh_vault_search(vault.to_str().unwrap().into(), false).unwrap()
}

fn search(vault: &Path, query: &str) -> Vec<VaultSearchHit> {
    search_vault(vault.to_str().unwrap().into(), query.into(), 100).unwrap()
}

fn highlighted(hit: &VaultSearchHit) -> Vec<String> {
    let units: Vec<u16> = hit.excerpt.encode_utf16().collect();
    hit.highlights
        .iter()
        .map(|range| {
            String::from_utf16(&units[range.start as usize..(range.start + range.length) as usize])
                .unwrap()
        })
        .collect()
}

#[test]
fn body_search_preserves_bytes_disambiguates_titles_and_maps_original_utf16() {
    let dir = tempdir().unwrap();
    let vault = dir.path();
    let filler = (0..200)
        .map(|i| format!("Background paragraph {i}.\r\n\r\n"))
        .collect::<String>();
    let prefix = format!(
        "\u{feff}---\r\ntitle: YAML duplicate\r\nsecret: metadataonlytoken\r\n---\r\n# Shared title\r\n\r\nEmoji 🧪 before target.\r\n\r\n{filler}"
    );
    let body = "Café 🧲 body **needle** across `formatting` and a [visible link](https://hiddenlinktoken.invalid).\r\nSecond soft line.\r\n";
    let source = format!("{prefix}{body}");
    write(vault, "Mechanics/A.md", &source);
    write(
        vault,
        "Electrical/B.md",
        "# Shared title\n\nBody needle across formatting appears here too.\n",
    );
    let before_a = fs::read(vault.join("Mechanics/A.md")).unwrap();
    let before_b = fs::read(vault.join("Electrical/B.md")).unwrap();
    assert_eq!(refresh(vault).indexed_notes, 2);
    let hits = search(vault, "body needle across formatting");
    assert_eq!(hits.len(), 2);
    assert!(hits.iter().all(|hit| hit.title == "Shared title"));
    let hit = hits
        .iter()
        .find(|hit| hit.relative_path == "Mechanics/A.md")
        .unwrap();
    assert_eq!(hit.folder, "Mechanics");
    assert_eq!(
        hit.paragraph_utf16_offset,
        prefix.encode_utf16().count() as u64
    );
    assert_eq!(highlighted(hit), ["body needle across formatting"]);
    assert!(hit.excerpt.contains("visible link"));
    assert!(search(vault, "metadataonlytoken").is_empty());
    assert!(search(vault, "hiddenlinktoken").is_empty());
    let accent = search(vault, "cafe");
    assert_eq!(accent.len(), 1);
    assert_eq!(highlighted(&accent[0]), ["Café"]);
    assert_eq!(fs::read(vault.join("Mechanics/A.md")).unwrap(), before_a);
    assert_eq!(fs::read(vault.join("Electrical/B.md")).unwrap(), before_b);
    assert_eq!(refresh(vault).updated_notes, 0);
    let rebuilt = refresh_vault_search(vault.to_str().unwrap().into(), true).unwrap();
    assert_eq!(rebuilt.updated_notes, 2);
    assert_eq!(search(vault, "body needle across formatting").len(), 2);
    assert_eq!(fs::read(vault.join("Mechanics/A.md")).unwrap(), before_a);
}

#[test]
fn refresh_handles_same_metadata_edits_new_files_renames_deletes_and_invalid_notes() {
    let dir = tempdir().unwrap();
    let vault = dir.path();
    write(vault, "a.md", "# A\n\noldword\n");
    assert_eq!(refresh(vault).updated_notes, 1);
    let path = vault.join("a.md");
    let times = fs::File::open(&path).unwrap().metadata().unwrap();
    write(vault, "a.md", "# A\n\nnewword\n");
    fs::File::options()
        .write(true)
        .open(&path)
        .unwrap()
        .set_times(
            fs::FileTimes::new()
                .set_modified(times.modified().unwrap())
                .set_accessed(times.accessed().unwrap()),
        )
        .unwrap();
    assert_eq!(refresh(vault).updated_notes, 1);
    assert!(search(vault, "oldword").is_empty());
    assert_eq!(search(vault, "newword").len(), 1);
    write(vault, "Imports/fresh.md", "# Import\n\nimportedtoken\n");
    assert_eq!(refresh(vault).indexed_notes, 2);
    assert_eq!(search(vault, "importedtoken").len(), 1);
    fs::rename(vault.join("a.md"), vault.join("renamed.md")).unwrap();
    let status = refresh(vault);
    assert_eq!(status.removed_notes, 1);
    assert_eq!(status.updated_notes, 1);
    assert_eq!(search(vault, "newword")[0].relative_path, "renamed.md");
    write(vault, "renamed.md", [0xff, 0xfe]);
    write(vault, "bad.md", [0xff]);
    fs::remove_file(vault.join("Imports/fresh.md")).unwrap();
    let status = refresh(vault);
    assert_eq!(status.indexed_notes, 0);
    assert_eq!(status.skipped_notes, 2);
    assert_eq!(status.removed_notes, 2);
    assert!(search(vault, "newword").is_empty());
    assert!(search(vault, "importedtoken").is_empty());
}

#[test]
fn open_revalidation_updates_offset_and_rejects_missing_or_changed_hits() {
    let dir = tempdir().unwrap();
    let vault = dir.path();
    write(vault, "a.md", "# A\n\ntarget phrase\n");
    refresh(vault);
    let resolve = |path: &str| {
        resolve_vault_search_hit(
            vault.to_str().unwrap().into(),
            path.into(),
            "target phrase".into(),
        )
        .unwrap()
    };
    let original = search(vault, "target phrase")[0].paragraph_utf16_offset;
    let prefix = "# A\r\n\r\n🧪 inserted paragraph.\r\n\r\n";
    write(vault, "a.md", format!("{prefix}target **phrase**\r\n"));
    let hit = resolve("a.md").unwrap();
    assert_ne!(hit.paragraph_utf16_offset, original);
    assert_eq!(
        hit.paragraph_utf16_offset,
        prefix.encode_utf16().count() as u64
    );
    write(vault, "a.md", "# A\n\nno match now\n");
    assert!(resolve("a.md").is_none());
    write(vault, "a.md", "# A\n\ntarget phrase\n");
    fs::rename(vault.join("a.md"), vault.join("moved.md")).unwrap();
    assert!(resolve("a.md").is_none());
    assert!(resolve("../moved.md").is_none());
    assert!(resolve(vault.join("moved.md").to_str().unwrap()).is_none());
    assert!(resolve("moved.md").is_some());
    fs::remove_file(vault.join("moved.md")).unwrap();
    assert!(resolve("moved.md").is_none());
}

#[test]
fn excludes_hidden_attachment_and_symlink_paths_and_caps_editor_size() {
    let dir = tempdir().unwrap();
    let vault = dir.path().join("vault");
    fs::create_dir(&vault).unwrap();
    for path in [
        ".hidden.md",
        ".config/a.md",
        "_assets/a.md",
        "note.assets/a.md",
        "caps.ASSETS/a.md",
    ] {
        write(&vault, path, "excludedtoken");
    }
    write(&vault, "visible.MD", "includedtoken");
    write(&vault, "too-large.md", "");
    fs::File::options()
        .write(true)
        .open(vault.join("too-large.md"))
        .unwrap()
        .set_len(16 * 1024 * 1024 + 1)
        .unwrap();
    #[cfg(unix)]
    {
        std::os::unix::fs::symlink(vault.join("visible.MD"), vault.join("linked.md")).unwrap();
        std::os::unix::fs::symlink(vault.join("_assets"), vault.join("linked-dir")).unwrap();
        write(dir.path(), "outside.md", "excludedtoken");
        std::os::unix::fs::symlink(dir.path().join("outside.md"), vault.join("outside-link.md"))
            .unwrap();
    }
    let status = refresh(&vault);
    assert_eq!(status.indexed_notes, 1);
    assert_eq!(status.skipped_notes, 1);
    assert!(search(&vault, "excludedtoken").is_empty());
    assert_eq!(
        search(&vault, "includedtoken")[0].relative_path,
        "visible.MD"
    );
}

#[test]
fn phrase_quoting_unicode_ranges_blocks_and_result_limits_are_safe() {
    let dir = tempdir().unwrap();
    let vault = dir.path();
    write(
        vault,
        "a.md",
        "# A\n\n🧪 e\u{301}nergie AND torque \"quoted\". 🔧\n\n- checklist phrase\n\n> quoted paragraph\n\n| Column | Other |\n| --- | --- |\n| table | value |\n\n```\ncode phrase\n```\n\nA tor**que** word.\n",
    );
    write(vault, "b.md", "# B\n\ntorque\n\ntorque\n\ntorque\n");
    refresh(vault);
    let hit = &search(vault, "energie")[0];
    assert_eq!(highlighted(hit), ["e\u{301}nergie"]);
    assert_eq!(hit.highlights[0].start, 3); // emoji occupies two UTF-16 units
    assert_eq!(search(vault, "AND torque").len(), 1);
    assert_eq!(search(vault, "\"quoted\"").len(), 1);
    assert!(search(vault, "torque OR absent").is_empty());
    for query in [
        "checklist phrase",
        "quoted paragraph",
        "table value",
        "code phrase",
        "torque word",
    ] {
        assert_eq!(search(vault, query).len(), 1, "{query}");
    }
    for query in ["🧪", "🔧"] {
        let hits = search(vault, query);
        assert_eq!(hits.len(), 1);
        assert_eq!(highlighted(&hits[0]), [query]);
    }
    for query in ["", "  ", "\"", "*", "NEAR("] {
        assert!(search(vault, query).is_empty(), "{query}");
    }
    assert_eq!(search(vault, "torque").len(), 2);
    assert_eq!(
        search_vault(vault.to_str().unwrap().into(), "torque".into(), 1)
            .unwrap()
            .len(),
        1
    );
    assert!(
        search_vault(vault.to_str().unwrap().into(), "torque".into(), 0)
            .unwrap()
            .is_empty()
    );
    assert!(search_vault(vault.to_str().unwrap().into(), "a".repeat(4097), 10).is_err());
}

#[test]
fn long_excerpts_stay_bounded_and_keep_a_highlight() {
    let dir = tempdir().unwrap();
    let vault = dir.path();
    write(
        vault,
        "a.md",
        format!(
            "# A\n\n{} 🧪 needle {}\n",
            "x".repeat(1000),
            "tail ".repeat(150)
        ),
    );
    refresh(vault);
    let hit = &search(vault, "needle")[0];
    assert!(hit.excerpt.chars().count() <= 362);
    assert_eq!(highlighted(hit), ["needle"]);
}

#[cfg(unix)]
#[test]
fn refuses_symlinked_cache_even_when_target_is_inside_vault() {
    let dir = tempdir().unwrap();
    let vault = dir.path();
    fs::create_dir(vault.join("cache")).unwrap();
    std::os::unix::fs::symlink(vault.join("cache"), vault.join(".aether")).unwrap();
    assert!(refresh_vault_search(vault.to_str().unwrap().into(), false).is_err());
}
