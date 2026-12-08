# Aether Omni for Mac

Aether is a notes app. The workspace opens with folders on the left, a central writing page and a collapsible inspector on the right. The first run offers sample notes. Open Vault switches to any folder containing Markdown notes.

Use Command–N to create a page and Command–S to save. Click a paragraph to write, or use the pencil beside a block. Return splits the paragraph and continues a list. Return on an empty list item ends the list. Use Add Block or type / in a block to pick a heading, list, to-do, quote or divider. Command–E switches between the page and its Markdown source. Edits also save after a brief pause. Pages stay in the chosen vault. New Folder adds a folder under the current selection. The page list can filter note titles, filenames and first excerpts.

Import is a toolbar action. It brings files or a web page into the selected folder and opens the first imported note. Imported notes use the same Markdown storage as notes written in Aether.

Build this workspace with scripts/build_mac_demo.sh from the repository root. The app is named Aether Omni.app. Version 0.4 adds a folder library with document cards, a list view and Starred documents. Open a folder from the sidebar or directly from the library. A Markdown export copied into a vault preserves its nested directories and relative attachment paths. The first GitHub release contains the earlier import preview.

Version 0.5 adds Quick Open (⌘O). Type part of a title or folder, use the arrows to select a page, and press Return. Each match shows its vault-relative path. In the page editor, typing `[[` opens the same finder inline. Select a page to insert a Markdown-compatible link. Outline jumps to headings in the current page. Folder-card hover and press feedback, page arrival and inline suggestions respect the system Reduce Motion preference.

Version 0.6 adds Arrange blocks (⇧⌘R) in page view. Drag a row’s right-hand handle, or select a row and use ⌥↑ or ⌥↓. Apply saves the new order, Cancel discards the proposed moves, and ⌘Z undoes an applied move. A paragraph, list with nested items, quote, fenced code sample or Markdown table moves as a unit. Headings move on their own. The editor preserves the original block text and checks the new order for Markdown structures that would merge or change meaning.

Version 0.7 adds six-dot handles in the left margin of the note page. Drag the handle beside a paragraph or the first item of a checklist. The coloured line marks the insertion point. Release to move the whole block and save the note. Drop outside the note to cancel, or press ⌘Z to undo a move. Each handle also has Move up and Move down accessibility actions.

## Writing studio (0.8)

Open a note and use **Insert**, **Format**, **Style** or **Info** on the right. Press ⌥⌘I to show or hide these tools. Style offers light, dark and system appearance, plus per-page paper, typeface and reading width. The translucent window surfaces respect Reduce Transparency. In-page drag feedback and tab transitions respect Reduce Motion.

Type `/whiteboard` in an empty paragraph and press Return to draw inline. Open the board in the bundled Velin Linked Boards window to work on the same file at a larger size. The note stores a relative Markdown link to the board. Insert also lets you link another board or import an Excalidraw JSON scene. A conversion report identifies unsupported elements and links to the preserved original. A board brought in from outside the vault is copied into the vault.

**Info → Connections → Mind map** shows linked and suggested pages. Select related pages and choose **Ask selected pages** to ask the bundled local model about those sources. **Ask** at the foot of the inspector works on the current note.

For a lecture, open **Class session**. Use **Add script** to paste a transcript or **Record microphone** to capture classroom audio. Close the panel with **Done** to keep writing. Stopping the recording starts local English transcription and creates the brief. During recording, **Last 5 minutes** gives a local recap with playable source times while the microphone keeps recording. The latest saved brief appears below the note. **Make brief** also works with a supplied script and notes. Summary, source passages, next actions and any recorded audio are stored beside the page under `<note>.assets/Lectures/`. Each action can be added to Apple Reminders. A submitted reminder is marked in the session so pressing the button again cannot create the same request.

### Writing and navigation in 0.8.5

Press **⌘N**, type a title and press **Return** to keep writing. The **Aa** menu changes a paragraph’s style. Click **Checklist** for round, clickable tasks. Return continues a list and Return on an empty item ends it. Headings, bullets and checklists keep their Markdown markers on disk while you edit their text. Use **⌘E** for the complete Markdown source.

Type **/** and use the arrow keys and Return to insert a block. **Continue writing** places the caret at the end of the page. In a paragraph, the left arrow at the beginning and the right arrow at the end move to the neighbouring text block. Six-dot handles still move paragraphs and checklists within the page.

### Themes and previews in 0.8.4

Click **Themes** in the library to choose one of 20 vault presets. Each has light and dark colors, a typeface, paper texture, reading width and block spacing. The editor, library, preview and mind map use the preset. An explicit page paper or typeface takes precedence in the writing studio. The vault’s Style Settings also let you adjust the accent, width and spacing separately.

Click the **eye** on a card or list row to read a preview. **Next related** follows the highest-ranked page you haven’t visited in that preview. Use **Back** to retrace your steps, **Done** to return to the library or **Open note** to open the current page. Aether checks saved wiki-links and backlinks first, then shared tags and words. Previewing never adds links to your files. Long notes show their first 12,000 characters in the preview.

### Study tools in 0.8.3

Open **Vault Tools → TaskNotes** to choose a due date and create a task. Aether writes it as a Markdown file in the vault’s **Tasks** folder. **Start timer** and **Stop timer** write timestamps to its frontmatter. Time continues to accrue while the app is closed until you stop the timer.

**Claudian · Ask This Note** uses the local Qwen model and your open draft. Use **Source** to ask about one heading and its subsections. **Style Settings** changes the current vault’s accent, reading width and block spacing. **Reset** restores the defaults. The page inspector’s **Wide page** switch overrides the vault’s reading width.

Open a Markdown board and choose **Kanban Board**. Drop a card onto another column or use its ellipsis menu to move it. If a regular page or the library is open, **Create Kanban board** creates a separate Markdown file.

### Vault Tools in 0.8.2

The Mac menu bar has a **Vault Tools** menu. **Ask Vault Copilot** quotes passages from your Markdown notes, including edits to the open note. Click a source to open its page. **Git History** takes a named snapshot of the vault’s Markdown files and lets you preview and restore versions of the current note. History stays on this Mac, with a separate history for each vault path.

With a page open, choose **Edit Markdown Tables** to edit cells or add a row or column. Click **Apply to note** to save the edit through the editor. **Daily Notes Calendar** opens or creates the page for the selected day. An Aether vault uses `Daily Notes/YYYY-MM-DD.md`. In an Obsidian vault the calendar follows the daily-note folder setting, defaulting to the vault root.

### Writing studio update 0.8.1

Create a page with ⌘N, enter its title, then press Return and keep writing. Each new paragraph gets its own six-dot handle. Drag the first handle of a checklist to move it with its checked states. ⌘Z restores the previous order.

Choose **Info → Connections → Mind map → This note** to explore the current page’s headings. Click a parent to fold or expand its branch. **Related notes** opens the map of connections to other pages.

If Aether or the Mac stops during recording, reopen the same note and choose **Review unfinished recording → Recover recording**. Aether transcribes the complete audio samples saved to disk and keeps the original recording. Short class briefs identify each selected passage by recording time, script line or note line.

The [Obsidian compatibility register](../../../compatibility/obsidian/README.md) lists individual features already available, their upstream projects and limitations.

Run the disk smoke check with `swiftc -swift-version 6 -parse-as-library apps/apple/Demo/NoteFiles.swift apps/apple/Demo/VaultMarkdown.swift apps/apple/Demo/Tests/NoteFilesCheck.swift -o /tmp/aether-note-test && /tmp/aether-note-test`. It checks name collisions, UTF-8 and frontmatter handling, saving, and recovery after an external edit.

## Obsidian vaults

Choose the existing Obsidian vault directory with Open Vault. Aether reads and writes the Markdown files in place and leaves the hidden .obsidian settings directory alone. In the page view, wiki-links resolve by filename, vault-relative path or explicit relative path. Links can have an alias and can jump to a heading or block marker. Backlinks list the notes in the current vault that link to this page. When names are duplicated, Aether checks the source folder first and asks for a qualified path if the reference stays ambiguous.

Aether includes a focused page editor and a source editor for the same Markdown. The inspector includes individual native adaptations of selected Obsidian features. The app does not load arbitrary Obsidian JavaScript plugins.

Run the wiki-link smoke check with `swiftc -swift-version 6 -parse-as-library apps/apple/Demo/NoteFiles.swift apps/apple/Demo/VaultMarkdown.swift apps/apple/Demo/Tests/VaultMarkdownCheck.swift -o /tmp/aether-vault-check && /tmp/aether-vault-check`.
