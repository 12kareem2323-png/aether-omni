use aether_core::{import_pipeline, index};
use anyhow::{Result, bail};
use std::{env, path::Path};

fn main() -> Result<()> {
    let args: Vec<_> = env::args().skip(1).collect();
    match args.as_slice() {
        [op, vault, folder, source] if op == "import" => {
            let receipt = import_pipeline::run(Path::new(vault), folder, source, None, None, None)?;
            println!("{}", serde_json::to_string_pretty(&receipt)?);
        }
        [op, vault, q] if op == "search" => {
            for path in index::search(Path::new(vault), q)? {
                println!("{path}");
            }
        }
        [op, vault] if op == "reindex" => {
            let root = Path::new(vault).canonicalize()?;
            println!("Indexed {} notes", index::index_tree(&root, &root, true)?);
        }
        _ => bail!(
            "Usage: aether import VAULT FOLDER FILE_OR_URL | search VAULT PHRASE | reindex VAULT"
        ),
    }
    Ok(())
}
