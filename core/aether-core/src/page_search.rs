use nucleo_matcher::{
    Config, Matcher, Utf32Str,
    pattern::{AtomKind, CaseMatching, Normalization, Pattern},
};

#[derive(Clone, uniffi::Record)]
pub struct PageCandidate {
    pub title: String,
    pub relative_path: String,
}

/// A Quick Open session changes its query far more often than its catalogue.
/// Cross the language boundary once for a given list of titles and paths.
#[derive(uniffi::Object)]
pub struct PageRanker {
    pages: Vec<PageCandidate>,
}

#[uniffi::export]
impl PageRanker {
    #[uniffi::constructor]
    pub fn new(pages: Vec<PageCandidate>) -> std::sync::Arc<Self> {
        std::sync::Arc::new(Self { pages })
    }

    pub fn matches(&self, query: String, limit: u32) -> Vec<u32> {
        rank(&query, &self.pages, limit as usize)
    }
}

/// Return indices into the caller's snapshot. Input order breaks ties, so identical
/// names remain distinct and the caller can supply its preferred order for a blank query.
#[uniffi::export]
pub fn rank_vault_pages(query: String, pages: Vec<PageCandidate>, limit: u32) -> Vec<u32> {
    rank(&query, &pages, limit as usize)
}

fn rank(query: &str, pages: &[PageCandidate], limit: usize) -> Vec<u32> {
    if limit == 0 || pages.is_empty() {
        return Vec::new();
    }
    let query = query.trim();
    if query.is_empty() {
        return (0..pages.len().min(limit) as u32).collect();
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
        // A title hit always takes priority. Only do a second fuzzy match
        // when the title failed. Exact paths still win their original ties.
        if let Some(score) = title.or_else(|| {
            pattern.score(
                Utf32Str::new(&page.relative_path, &mut scratch),
                &mut matcher,
            )
        }) {
            let exact = page.title.eq_ignore_ascii_case(query)
                || page.relative_path.eq_ignore_ascii_case(query);
            ranked.push((
                std::cmp::Reverse((exact, title.is_some(), score)),
                index as u32,
            ));
        }
    }
    if ranked.len() > limit {
        ranked.select_nth_unstable(limit);
        ranked.truncate(limit);
    }
    ranked.sort_unstable();
    ranked.into_iter().map(|(_, index)| index).collect()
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

    #[test]
    fn cached_ranking_preserves_exact_paths_unicode_and_every_prefix() {
        let pages = (0..137)
            .map(|i| PageCandidate {
                title: ["Lab notes", "Trolley", "Floor", "Rêve", "力学"][i % 5].into(),
                relative_path: if i == 40 {
                    "Lab".into()
                } else {
                    format!("Lab {i}/Rêve.md")
                },
            })
            .collect::<Vec<_>>();
        let index = PageRanker::new(pages.clone());
        for query in ["", "lab", "reVe", "力学", "trol", "lab 4", "not here"] {
            let sorted = rank_vault_pages(query.into(), pages.clone(), u32::MAX);
            for limit in [0, 1, 3, 17, 136, 137, 500] {
                assert_eq!(
                    index.matches(query.into(), limit),
                    sorted[..sorted.len().min(limit as usize)]
                );
            }
        }
        assert_eq!(index.matches("Lab".into(), 1), vec![40]);
    }
}
