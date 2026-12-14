//! Render one explicitly selected note. No reads, network, or transclusion.
//! This code receives Markdown, never a path or a handle to the vault.
use crate::{ImportError, markdown_ast::Document};
use comrak::{Arena, Options, format_html, nodes::NodeValue, parse_document};
use url::Url;

fn error(detail: &str) -> ImportError {
    ImportError::Failed {
        detail: detail.to_owned(),
    }
}

fn external_http(raw: &str) -> bool {
    Url::parse(raw).is_ok_and(|url| {
        matches!(url.scheme(), "http" | "https")
            && url.has_host()
            && url.username().is_empty()
            && url.password().is_none()
    })
}

/// Export a safe HTML fragment. Keep visible labels, never load image sources.
/// An unclear metadata boundary blocks export to protect private YAML.
#[uniffi::export]
pub fn render_study_body(markdown: String, allow_web_links: bool) -> Result<String, ImportError> {
    if markdown.len() > 1_048_576 {
        return Err(error("Export a page smaller than 1 MB."));
    }
    let document = Document::from_source(&markdown);
    let first = markdown
        .trim_start_matches('\u{feff}')
        .split(['\n', '\r'])
        .next()
        .unwrap_or_default();
    if document.frontmatter.is_none() && first.trim() == "---" {
        return Err(error(
            "Check the opening divider or close the note metadata before exporting.",
        ));
    }

    let arena = Arena::new();
    let mut options = Options::default();
    options.extension.table = true;
    options.extension.tasklist = true;
    options.extension.strikethrough = true;
    options.extension.wikilinks_title_after_pipe = true;
    let root = parse_document(&arena, document.body(), &options);
    // Collect first. Detaching during depth-first traversal can skip siblings.
    for node in root.descendants().skip(1).collect::<Vec<_>>() {
        match &mut node.data.borrow_mut().value {
            NodeValue::Link(link) if allow_web_links && external_http(&link.url) => {
                link.title.clear();
            }
            NodeValue::Image(_) | NodeValue::Link(_) | NodeValue::WikiLink(_) => {
                while let Some(child) = node.first_child() {
                    node.insert_before(child);
                }
                node.detach();
            }
            NodeValue::HtmlBlock(_) | NodeValue::HtmlInline(_) | NodeValue::Raw(_) => node.detach(),
            NodeValue::CodeBlock(block) => {
                let tag = block.info.split_whitespace().next().unwrap_or_default();
                if matches!(
                    tag.to_ascii_lowercase().as_str(),
                    "dataview" | "dataviewjs" | "aether-query" | "aether-view"
                ) {
                    node.detach();
                } else {
                    // A fence info string can contain private file paths.
                    block.info.clear();
                }
            }
            _ => {}
        }
    }
    let mut output = String::new();
    format_html(root, &options, &mut output).map_err(|_| error("Could not render this page."))?;
    Ok(output)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn removes_metadata_destinations_tracking_and_executable_content() {
        let source = "\u{feff}---\r\nsecret: hidden\r\n---\r\n# Dynamics\n\
            [[private/path|revision]] [Study](<notes/secret.md>) ![Sketch](https://image.example)\n\
            [A](javascript:alert%281%29) [B](file:///etc/hosts) [C](https://x:y@example.org)\n\
            [D](https://example.org/path \"secret\")\n\n\
            <script>secret()</script>\n\n\
            ~~~dataview\nLIST FROM \"secret\"\n~~~\n\n- [x] **Complete**\n";
        for allow in [true, false] {
            let page = render_study_body(source.into(), allow).unwrap();
            for forbidden in [
                "private/",
                "secret",
                "<img",
                "image.example",
                "javascript:",
                "/etc/",
                "x:y",
                "<script",
            ] {
                assert!(!page.contains(forbidden), "{page}");
            }
            for text in [
                "<h1>Dynamics",
                "Study",
                "revision",
                "Sketch",
                "<strong>Complete</strong>",
                "checkbox",
            ] {
                assert!(page.contains(text), "{page}");
            }
            assert_eq!(page.matches("href=").count(), usize::from(allow));
        }
    }

    #[test]
    fn preserves_visible_examples_and_refuses_ambiguous_sources() {
        let page = render_study_body("~~~html\n<script>b</script>\n~~~\n".into(), false).unwrap();
        assert!(page.contains("&lt;script&gt;"));
        assert!(render_study_body("---\rsecret: a".into(), false).is_err());
        assert!(render_study_body("a".repeat(1_048_577), true).is_err());
    }
}
