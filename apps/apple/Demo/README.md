# Aether Omni for Mac

Aether is a notes app. The workspace opens with folders on the left, pages in the middle, and a reading and editing surface on the right. The first run offers sample notes. Open Vault switches to any folder containing Markdown notes.

Use Command–N to create a note, Command–E to switch between reading and Markdown editing, and Command–S to save. Edits also save after a brief pause. Pages stay in the chosen vault. New Folder adds a folder under the current selection. The page list can filter note titles, filenames and first excerpts.

Import is a toolbar action. It brings files or a web page into the selected folder and opens the first imported note. Imported notes use the same Markdown storage as notes written in Aether.

Build this workspace with scripts/build_mac_demo.sh from the repository root. The app is named Aether Omni.app. Version 0.2 is the local notes preview. The first GitHub release contains the earlier import preview.

Study Studio, Whiteboard, and collaboration are future tools within the notes workspace.

Run the disk smoke check with `swiftc -parse-as-library apps/apple/Demo/NoteFiles.swift apps/apple/Demo/Tests/NoteFilesCheck.swift -o /tmp/aether-note-test && /tmp/aether-note-test`. It checks name collisions, UTF-8 and frontmatter handling, saving, and recovery after an external edit.
