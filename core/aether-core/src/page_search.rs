use nucleo_matcher::{
    Config, Matcher, Utf32Str,
    pattern::{AtomKind, CaseMatching, Normalization, Pattern},
};

#[derive(uniffi::Record)]
pub struct PageCandidate {
    pub title: String,
    pub relative_path: String,
}

/// Return indices into the caller's snapshot. Input order breaks ties, so identical
/// names remain distinct and the caller can supply its preferred order for a blank query.
#[uniffi::export]
pub fn rank_vault_pages(query: String, pages: Vec<PageCandidate>, limit: u32) -> Vec<u32> {
    let query = query.trim();
    if query.is_empty() {
        return (0..pages.len().min(limit as usize) as u32).collect();
    }
    let pattern = Pattern::new(
        query,
        CaseMatching::Ignore,
        Normalization::Smart,
        AtomKind::Fuzzy,
    );
    let mut matcher = Matcher::new(Config::DEFAULT);
    let mut scratch = Vec::new();
    let mut ranked = Vec::new();
    for (index, page) in pages.iter().enumerate() {
        let title = pattern.score(Utf32Str::new(&page.title, &mut scratch), &mut matcher);
        let path = pattern.score(
            Utf32Str::new(&page.relative_path, &mut scratch),
            &mut matcher,
        );
        if let Some(score) = title.or(path) {
            let exact = page.title.eq_ignore_ascii_case(query)
                || page.relative_path.eq_ignore_ascii_case(query);
            ranked.push((
                std::cmp::Reverse((exact, title.is_some(), score)),
                index as u32,
            ));
        }
    }
    ranked.sort_unstable();
    ranked
        .into_iter()
        .take(limit as usize)
        .map(|(_, index)| index)
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn find(query: &str, limit: u32) -> Vec<u32> {
        let pages = [
            ("Study plans", "Study plans.md"),
            ("Engineering", "Year 1/Énergie.md"),
            ("Study", "Room A/Study.md"),
            ("Study", "Room B/Study.md"),
        ]
        .map(|(title, path)| PageCandidate {
            title: title.into(),
            relative_path: path.into(),
        });
        rank_vault_pages(query.into(), pages.into(), limit)
    }

    #[test]
    fn searches_titles_and_paths_and_keeps_duplicate_pages() {
        assert_eq!(find("Study", 2), [2, 3]);
        assert_eq!(find("yr1 nerg", 10), [1]);
        assert_eq!(find("Room B", 10), [3]);
        assert_eq!(find("   ", 2), [0, 1]);
        assert!(find("zzqzzq", 10).is_empty());
        assert!(find("study", 0).is_empty());
    }
}
