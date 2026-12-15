# Velin linked whiteboards

The native canvas, Metal ink renderer and board codec in `Upstream` come from [Velin](https://github.com/12kareem2323-png/karim-ink/tree/0155b3e776f0aa55fc9ffd09693f10a663557403/macos/Sources/EngineeringBoard) under its MIT licence. The upstream revision calls the application SketchGlide. BoardFile, ChromePalette and PenContextPanel only include the declarations used by this integration. DrawingSession adds a method to invalidate history after an external edit. Both desktop processes load the same signed library.

New boards and imported external copies live beside the note under `_assets/Whiteboards`. Existing vault drawings are linked in place. The shared codec supports version 1 drawings up to 16 MB in this editor. Directory events refresh visible boards after atomic saves. Participating writers share a per-file advisory lock, merge independent ink appends and preserve an attempted conflicting edit in a recovery file. The adjacent lock file can persist across launches. Open in Velin starts the included Velin Linked Boards editor with the actual vault file.

The installed standalone legacy app supports importing these files into its private library. Changes to a separately imported copy stay with that copy.

## Excalidraw JSON import

Choose a version 2 `.excalidraw` JSON export in the board picker. The importer converts freehand strokes, straight lines and arrows, rectangles, ellipses and text into editable Velin objects. It preserves sampled pressure, stroke colour, width, opacity, position relative to other objects, rotation and object locking. Multi-segment lines become ink paths. The editable result uses Velin's rendering of fonts, outlines and fills.

The note contains a conversion report and a link to a byte-preserving copy of the source. The report counts skipped element types and describes appearance changes. Images, diamonds, frames and embedded web objects stay in the archived scene. If every visible item is unsupported, the importer reports the reason and creates no board. The editable board and the original are independent after conversion. An Obsidian drawing stored as a Markdown wrapper can be exported from Excalidraw to this JSON format.

The reader is independently written against the [Excalidraw JSON schema](https://docs.excalidraw.com/docs/codebase/json-schema) and uses Velin's board codec. Each source and output has a 16 MiB limit. A scene can contain up to 10,000 elements, 100,000 converted points and a 30,000-point page extent. The file picker does not load plugin scripts or follow links in the scene.

## Notebook controls

The inline editor scrolls with the note. Hold Option while scrolling to move around a board, or pinch to zoom. The separate Velin window keeps direct scrolling. The percentage menu can fit the paper or the current drawing. Resizing a fitted sheet keeps it centred until you pan or zoom. These input changes are local to the copy of CanvasView in this project.

New boards inherit an appropriate paper from the page at creation. A theme change leaves saved work alone. The drawing toolbar has eight editable diagrams. Open the grid icon to preview graph axes, a mind map, process flow, comparison circles, a forces diagram, a results table, a timeline and a sine wave. A single undo removes a newly inserted diagram. The options menu also includes a ruler, protractor, selection order, and local PNG export. The bitmap includes off-sheet marks, has a longest edge of at most 3840 pixels and omits tool and selection overlays. BoardRenderer preserves plain dark paper on export. BoardRenderer also resolves the six standard swatches to brighter shades on dark and blueprint paper. Custom colours stay as drawn. DrawingSession starts a linked board with a 4 pt fineliner so it remains visible in a narrow note. The original brush widths of saved strokes remain intact.
