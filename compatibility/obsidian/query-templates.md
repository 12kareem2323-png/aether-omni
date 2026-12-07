# Vault templates and Dataview queries

## Insert a template

Open the destination page. In its **Info** tab, choose **Insert vault template…**, search for a Markdown file in the open vault, and select it. Aether inserts its body at the current editor insertion point. The template's YAML stays in the source file. You can keep templates in any folder.

| Token | Result |
| --- | --- |
| `{{title}}` or `<% tp.file.title %>` | Destination filename without its extension |
| `{{date}}` or `<% tp.date.now() %>` | Local date as YYYY-MM-DD |
| `{{time}}` | Local 24-hour time as HH:mm |
| `<% tp.date.now("MMMM D, YYYY") %>` | A date such as December 7, 2026 |

The supported double-quoted date patterns are `YYYY-MM-DD`, `DD/MM/YYYY`, `MMMM D, YYYY`, `dddd` and `HH:mm`. All tokens in one insertion share a timestamp. Unrecognised expressions, JavaScript commands, file operations and user scripts stay as literal text.

## Add a live list or table

Choose **Info → Insert live query** to insert a `dataview` code fence. Edit its contents to adjust the source or fields. Click a result to open its note. The following block shows up to ten notes in Spring Term and its subfolders.

```dataview
TABLE status AS "Review", file.path
FROM "Spring Term"
LIMIT 10
```

To find notes tagged `study` or a descendant such as `study/physics`, use the following query.

```dataview
LIST FROM #study
```

The query accepts a single optional source, either a vault-relative folder in double quotes or a tag. Omitting the source searches the vault. Rows follow the vault catalogue's order. The default limit is 50 and the supported range is 1–100. A table includes a clickable File column and accepts up to six extra fields, with optional double-quoted aliases. Available fields include `file.name`, `file.folder`, `file.path`, `file.tags` and simple top-level scalar frontmatter fields. Tags can come from a frontmatter list or inline Markdown outside fenced code. Tag matching ignores case. The page's current draft participates in the results.

The native reader handles common one-line scalar properties and simple tag lists. Advanced YAML, expressions, GROUP BY, WHERE, SORT, TASK, inline DQL and DataviewJS are outside this implementation. Unsupported query syntax displays an inline message. The query engine reads the vault locally on a cancellable utility task and adds zero runtime dependencies.

## Provenance

Aether implements the syntax above independently in Swift. The original community plugins and their JavaScript runtimes are not bundled. The project compatibility catalogue records the inspected revisions, sources and licences. [Templater source](https://github.com/SilentVoid13/Templater/tree/006dc61f64902dc9c72cad15c26b988576339719) · [Dataview source](https://github.com/blacksmithgu/obsidian-dataview/tree/5ad0994ff384cbb797de382e7edff2388141b73a)
