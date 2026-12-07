//! Markdown source remains the serialization. The syntax tree is a read-only view.
use anyhow::{Result, bail};
use comrak::{Arena, Options, nodes::NodeValue, parse_document};

pub struct Document<'a> {
    source: &'a str,
    body_offset: usize,
    pub frontmatter: Option<&'a str>,
}

impl<'a> Document<'a> {
    pub fn parse(source: &'a str) -> Result<Self> {
        Ok(Self::from_source(source))
    }

    pub(crate) fn from_source(source: &'a str) -> Self {
        let text = source.strip_prefix('\u{feff}').unwrap_or(source);
        let bom = source.len() - text.len();
        let mut lines = source_lines(text);
        let first = lines.next().unwrap_or("");
        if first.trim_end_matches(['\r', '\n', ' ', '\t']) != "---" {
            return Self {
                source,
                body_offset: bom,
                frontmatter: None,
            };
        }
        let start = bom + first.len();
        let mut end = start;
        for line in lines {
            if matches!(
                line.trim_end_matches(['\r', '\n', ' ', '\t']),
                "---" | "..."
            ) {
                return Self {
                    source,
                    body_offset: end + line.len(),
                    frontmatter: Some(&source[start..end]),
                };
            }
            end += line.len();
        }
        // A leading horizontal rule may also be ordinary Markdown. Preserve it.
        Self {
            source,
            body_offset: bom,
            frontmatter: None,
        }
    }

    pub fn serialize(&self) -> &str {
        self.source
    }
    pub fn body(&self) -> &'a str {
        &self.source[self.body_offset..]
    }
    pub fn replace_body(&self, body: &str) -> String {
        format!("{}{body}", &self.source[..self.body_offset])
    }
    pub fn plain_text(&self) -> String {
        let arena = Arena::new();
        let mut options = Options::default();
        options.extension.table = true;
        options.extension.tasklist = true;
        options.extension.strikethrough = true;
        options.extension.wikilinks_title_after_pipe = true;
        let root = parse_document(&arena, self.body(), &options);
        let mut out = String::new();
        for node in root.descendants() {
            let data = node.data.borrow();
            let part: &str = match &data.value {
                NodeValue::Text(value) => value,
                NodeValue::Code(code) => &code.literal,
                NodeValue::CodeBlock(code) => &code.literal,
                _ => continue,
            };
            out.push_str(part);
            out.push(' ');
        }
        out
    }
    pub fn title(&self) -> Result<Option<String>> {
        let Some(yaml) = self.frontmatter else {
            return Ok(None);
        };
        if yaml.len() > 1024 * 1024 {
            bail!("Frontmatter exceeds 1 MiB");
        }
        let values: serde_yml::Value = serde_yml::from_str(yaml)?;
        Ok(values
            .get("title")
            .and_then(|value| value.as_str())
            .map(str::to_owned))
    }
}

/// Yield the original bytes of each physical line, including its own line ending.
pub(crate) fn source_lines(mut text: &str) -> impl Iterator<Item = &str> {
    std::iter::from_fn(move || {
        if text.is_empty() {
            return None;
        }
        let end = text.find(['\r', '\n']).map_or(text.len(), |i| {
            i + if text[i..].starts_with("\r\n") { 2 } else { 1 }
        });
        let (line, remaining) = text.split_at(end);
        text = remaining;
        Some(line)
    })
}
