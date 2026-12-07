# Aether Omni for Mac

Aether is a notes app. The workspace opens with folders on the left, pages in the middle, and a reading and editing surface on the right. The first run offers sample notes. Open Vault switches to any folder containing Markdown notes.

Use Command–N to create a page and Command–S to save. Edit a block with its pencil or double-click the text. Use Add Block or type / in a block to pick a heading, list, to-do, quote or divider. Command–E switches between the page and its Markdown source. Edits also save after a brief pause. Pages stay in the chosen vault. New Folder adds a folder under the current selection. The page list can filter note titles, filenames and first excerpts.

Import is a toolbar action. It brings files or a web page into the selected folder and opens the first imported note. Imported notes use the same Markdown storage as notes written in Aether.

Build this workspace with scripts/build_mac_demo.sh from the repository root. The app is named Aether Omni.app. Version 0.4 adds a folder library with document cards, a list view and Starred documents. Open a folder from the sidebar or directly from the library. A Markdown export copied into a vault preserves its nested directories and relative attachment paths. The first GitHub release contains the earlier import preview.

Version 0.5 adds Quick Open (⌘O). Type part of a title or folder, use the arrows to select a page, and press Return. Each match shows its vault-relative path. In the page editor, typing `[[` opens the same finder inline. Select a page to insert a Markdown-compatible link. Outline jumps to headings in the current page. Folder-card hover and press feedback, page arrival and inline suggestions respect the system Reduce Motion preference.

Version 0.6 adds Arrange blocks (⇧⌘R) in page view. Drag a row’s right-hand handle, or select a row and use ⌥↑ or ⌥↓. Apply saves the new order, Cancel discards the proposed moves, and ⌘Z undoes an applied move. A paragraph, list with nested items, quote, fenced code sample or Markdown table moves as a unit. Headings move on their own. The editor preserves the original block text and checks the new order for Markdown structures that would merge or change meaning.

Version 0.7 adds six-dot handles in the left margin of the note page. Drag the handle beside a paragraph or the first item of a checklist. The coloured line marks the insertion point. Release to move the whole block and save the note. Drop outside the note to cancel, or press ⌘Z to undo a move. Each handle also has Move up and Move down accessibility actions.

Study Studio, Whiteboard, and collaboration are future tools within the notes workspace.

Run the disk smoke check with `swiftc -swift-version 6 -parse-as-library apps/apple/Demo/NoteFiles.swift apps/apple/Demo/VaultMarkdown.swift apps/apple/Demo/Tests/NoteFilesCheck.swift -o /tmp/aether-note-test && /tmp/aether-note-test`. It checks name collisions, UTF-8 and frontmatter handling, saving, and recovery after an external edit.

## Obsidian vaults

Choose the existing Obsidian vault directory with Open Vault. Aether reads and writes the Markdown files in place and leaves the hidden .obsidian settings directory alone. In the page view, wiki-links resolve by filename, vault-relative path or explicit relative path. Links can have an alias and can jump to a heading or block marker. Backlinks list the notes in the current vault that link to this page. When names are duplicated, Aether checks the source folder first and asks for a qualified path if the reference stays ambiguous.

Aether includes a focused page editor and a source editor for the same Markdown. Obsidian plugins, themes, attachment transclusion and graph view are outside this preview.

Run the wiki-link smoke check with `swiftc -swift-version 6 -parse-as-library apps/apple/Demo/NoteFiles.swift apps/apple/Demo/VaultMarkdown.swift apps/apple/Demo/Tests/VaultMarkdownCheck.swift -o /tmp/aether-vault-check && /tmp/aether-vault-check`.
