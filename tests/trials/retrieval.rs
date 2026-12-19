//! A release-mode replay for both the baseline and current core.
//! copied into a disposable workspace by replay.py.
use aether_core::{
    page_search::{self, PageCandidate},
    vault_search::{refresh_vault_search, resolve_vault_search_hit, search_vault},
};
use serde_json::json;
use std::{fs, hint::black_box, time::Instant};

fn ms(start: Instant) -> f64 {
    start.elapsed().as_secs_f64() * 1000.
}

fn main() {
    let mut args = std::env::args().skip(1);
    let vault = args.next().unwrap();
    let n: usize = args.next().unwrap().parse().unwrap();
    let pages: Vec<_> = (0..n)
        .map(|i| {
            let course = ["Mechanics", "Material science", "Optics", "Circuits"][i % 4];
            let title = format!("{} • Lesson {:05}", course, i);
            let path = format!("chapter-{i:05}.md");
            (title, path)
        })
        .collect();
    let candidates = || {
        pages
            .iter()
            .map(|(a, b)| PageCandidate {
                title: a.clone(),
                relative_path: b.clone(),
            })
            .collect::<Vec<_>>()
    };
    let start = Instant::now();
    #[cfg(trial_new)]
    let catalog = page_search::PageRanker::new(candidates());
    let setup_ms = ms(start);
    let mut times = Vec::new();
    let mut sequences = vec![];
    for q in [
        "m",
        "me",
        "mec",
        "mech",
        "mecha",
        "mechan",
        "mechanic",
        "mechanics",
        "cir",
        "opt",
        "opti",
        "optic",
        "chapter",
        "xyz",
    ] {
        let start = Instant::now();
        #[cfg(trial_new)]
        let hits = catalog.matches(q.into(), 20);
        #[cfg(not(trial_new))]
        let hits = page_search::rank_vault_pages(q.into(), candidates(), 20);
        times.push(ms(start));
        sequences.push(hits);
    }
    let start = Instant::now();
    let status = refresh_vault_search(vault.clone(), true).unwrap();
    assert_eq!(status.indexed_notes, n as u64);
    let index_ms = ms(start);
    let start = Instant::now();
    let clean = refresh_vault_search(vault.clone(), false).unwrap();
    let unchanged_ms = ms(start);
    assert_eq!(clean.updated_notes, 0);
    let mut queries = vec![];
    let mut resolves = vec![];
    let mut first = vec![];
    for _ in 0..6 {
        let start = Instant::now();
        let fetched = search_vault(vault.clone(), "applied loads".into(), 30).unwrap();
        queries.push(ms(start));
        assert_eq!(fetched.len(), 30);
        let hit = &fetched[0];
        first.push(hit.relative_path.clone());
        let start = Instant::now();
        let full = resolve_vault_search_hit(
            vault.clone(),
            hit.relative_path.clone(),
            "applied loads".into(),
        )
        .unwrap()
        .unwrap();
        resolves.push(ms(start));
        assert_eq!(full.paragraph_utf16_offset, hit.paragraph_utf16_offset);
        let text =
            fs::read_to_string(std::path::Path::new(&vault).join(&full.relative_path)).unwrap();
        let start = text
            .encode_utf16()
            .take(full.paragraph_utf16_offset as usize)
            .count();
        let line =
            String::from_utf16(&text.encode_utf16().skip(start).collect::<Vec<_>>()).unwrap();
        assert!(line.lines().next().unwrap().contains("applied loads"));
    }
    let rare = search_vault(vault.clone(), "calibrationneedle".into(), 30).unwrap();
    assert_eq!(rare.len(), 1);
    let positive = rare[0].relative_path.clone();
    let path = std::path::Path::new(&vault).join(&positive);
    let saved = fs::read_to_string(&path).unwrap();
    fs::write(&path, "# Replacement\nThe marker has moved.\n").unwrap();
    refresh_vault_search(vault.clone(), false).unwrap();
    assert!(
        search_vault(vault.clone(), "calibrationneedle".into(), 30)
            .unwrap()
            .is_empty()
    );
    fs::write(&path, saved).unwrap();
    let result = json!({
        "catalogue_ms": setup_ms, "quick_ms": times, "quick_results": sequences,
        "index_ms": index_ms, "unchanged_ms": unchanged_ms, "common_ms": queries,
        "first_paths": first, "resolve_ms": resolves, "rare": positive,
        "notes": n, "position_checks": 6, "external_edit": true
    });
    println!("{}", black_box(result));
}
