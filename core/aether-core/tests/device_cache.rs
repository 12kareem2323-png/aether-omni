use aether_core::{
    index::use_device_search_cache,
    vault_search::{refresh_vault_search, search_vault},
};
use std::fs;
use tempfile::tempdir;

// Separate test process. A real application chooses one immutable cache
// root at startup and switches between vaults underneath it.
#[test]
fn synced_notebooks_do_not_share_sqlite_or_leak_results() {
    let root = tempdir().unwrap();
    let cache = root.path().join("Device index");
    let first = root.path().join("OneDrive/Physics");
    let second = root.path().join("GoogleDrive/Physics");
    assert!(!use_device_search_cache("relative".to_owned()));
    assert!(use_device_search_cache(
        cache.to_string_lossy().into_owned()
    ));
    assert!(use_device_search_cache(
        cache.to_string_lossy().into_owned()
    ));
    assert!(!use_device_search_cache(
        root.path().to_string_lossy().into_owned()
    ));
    for (dir, term) in [(&first, "momentum"), (&second, "density")] {
        fs::create_dir_all(dir).unwrap();
        fs::write(dir.join("Lab.md"), format!("# Measurements\n\n{term}")).unwrap();
        let name = dir.to_string_lossy().into_owned();
        assert_eq!(
            refresh_vault_search(name.clone(), true)
                .unwrap()
                .indexed_notes,
            1
        );
        assert_eq!(search_vault(name, term.to_string(), 5).unwrap().len(), 1);
        assert_eq!(fs::read_dir(dir).unwrap().count(), 1);
    }
    assert!(
        search_vault(
            first.to_string_lossy().into_owned(),
            "density".to_string(),
            5
        )
        .unwrap()
        .is_empty()
    );
    assert_eq!(fs::read_dir(&cache).unwrap().count(), 2);
    assert!(refresh_vault_search(root.path().to_string_lossy().into_owned(), true).is_err());
    fs::remove_dir_all(&cache).unwrap();
    for page in [first, second] {
        assert!(page.join("Lab.md").exists());
        assert_eq!(
            refresh_vault_search(page.to_string_lossy().into_owned(), false)
                .unwrap()
                .indexed_notes,
            1
        );
    }
}
