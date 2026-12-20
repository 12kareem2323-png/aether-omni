# Aether Omni for Mac • Notebook design

20 December 2026 • Version 0.12.0

## What makes a notes app useful in class?

A student should be able to write the next sentence now, find the explanation later and recover from an accidental edit. Aether keeps one ordinary Markdown page at the centre of those actions.

Two studies informed this design. In a ten-day field experiment, [Van Kleek and colleagues](https://eprints.soton.ac.uk/267100/) observed very short, quickly written notes that mixed several kinds of information and were rarely revised. In a controlled study with 43 video learners, [Fang and colleagues](https://doi.org/10.1145/3492840) reported greater engagement and less distraction on some measures when note taking had structure. These studies looked at different contexts, and neither measured Aether. The design gives you both a blank page and a structured Quick Class page.

## Friction and design decisions

The sources below document real limitations and recovery workflows. They do not establish a ranking of complaints or their frequency.

| What can go wrong | Evidence | How the Mac app responds |
|---|---|---|
| The lecturer moves on before you finish setting up a page. | The field study above found that people wrote brief notes rapidly. | Press ⌘N for a blank page or ⇧⌘N for a class. The caret lands in the writing area. A template gives you Key ideas, Questions and Next actions. Starting a class note leaves the microphone off. |
| The right page is missing when Wi-Fi drops. | [Notion's offline guide](https://www.notion.com/help/use-pages-offline) says subpages need their own download and initially includes the first 50 rows from a database’s first view. | Pages in a downloaded local vault are ordinary files. The assistant, text search, dictation and lesson tools work locally. A cloud folder can still contain placeholders. Keep important class files downloaded. |
| You remember a phrase but forget the note title. | [Notion's search guide](https://www.notion.com/help/search) distinguishes database search from searching page contents. [Obsidian Quick Switcher](https://help.obsidian.md/plugins/quick-switcher) and [Search](https://help.obsidian.md/plugins/search) separate navigation and content search. | ⌘O finds a title or folder. ⇧⌘F searches note text, scripts, marked moments and speech. ⌘K takes commands, questions and “find” followed by a phrase. |
| A recording is long and it is hard to find the useful minute. | [OneNote's recording guide](https://support.microsoft.com/en-us/office/record-audio-or-video-notes-b90fa4a2-253b-47ec-99bd-c9b368268465) describes time-linked notes and audio. | Mark a moment with ⇧⌘B. Open a class result to reach its timestamp. Playback waits for you. Briefs keep source excerpts to avoid inventing deadlines. |
| A second editor changes the same page. | [Microsoft's sync guide](https://support.microsoft.com/en-us/office/fix-issues-when-you-can-t-sync-onenote-299495ef-66d1-448f-90c1-b785a6968d45) explains same-paragraph version conflicts and misplaced sections. | Aether compares the original bytes on a coordinated save. If they differ, it keeps the draft open and offers Save a Copy. Automatic links recheck the note, destination and any class evidence before saving. |
| A student forgets to connect two differently worded explanations. | [Obsidian Backlinks](https://help.obsidian.md/plugins/backlinks) documents links and name-based unlinked mentions. | A local sentence model compares short passages. Strong matches can create Markdown links after saving or finishing class. The map displays the actual passages and highlights saved and suggested edges. |
| A delete or a correction loses work. | [Obsidian File recovery](https://help.obsidian.md/plugins/file-recovery) explains why local recovery and separate backups serve different purposes. [Apple's undo guidance](https://developer.apple.com/design/human-interface-guidelines/undo-and-redo) recommends predictable, named undo actions. | Use ⌘Z in the page editor or restore a note from Recently Deleted. Aether leaves linked media in place. Keep independent backups of the entire vault. |
| Busy motion distracts from writing. | [Apple's motion guidance](https://developer.apple.com/design/human-interface-guidelines/motion) calls for purposeful, optional motion. | Curved glass frames the page. Short animations follow selection, navigation, checklist changes, block moves and map connections. The Quick Class illustration responds to the pointer. macOS Reduce Motion and Reduce Transparency have fallback styles. |

## Taking a sketch from a phone to the Mac

The [trolley exercise](https://12kareem2323-png.github.io/aether-omni/#practice) opens a new browser note the first time. Later visits reopen that note, even if the student renames it. A different note with the same title stays separate. The explanation appears after the student writes below the force diagram. It stays outside the exported note.

**Save for Mac** takes a copy of the open page, with Markdown and editable Velin boards in one ZIP. **Share ZIP…** appears if the browser can pass that file to the system share sheet. Changing the note or switching pages clears the share button. Download a fresh copy to include later changes. If sharing is unavailable, the file in Downloads works on its own.

On the Mac, **File → Import Notes and Files…** accepts that ZIP or its whole expanded folder. Importing twice creates two independent copies. If an import finishes while the student is typing elsewhere, Aether updates the notebook and keeps the current page open.

For an offline example, choose **Help → Aether in 60 Seconds…** on the Mac. Each **Create practice note** action makes a fresh page and drawing, so repeating the lesson leaves a previous attempt intact. **Continue writing** keeps the paragraph below the checklist separate when the file is opened in another Markdown editor. It preserves the note’s line endings and an existing blank line.

### Sharing the question or the answer

To give a classmate the same starting point, use **Copy exercise link** in the browser or **Share tutorial → Copy practice link** on the Mac. To point out a step, copy a chapter link. These links use the public website address with a fixed exercise or chapter identifier. They exclude draft text, board data, local paths and unrelated query parameters. A classmate who already started the exercise will see their own saved attempt.

To send work you have actually done, use **Save for Mac** and review the ZIP before sharing it. The ZIP contains the text and drawings of your open note.

## How local connections work

A class card shows the first line the student wrote, including a short equation. The Quick Class date, initial review task and standard section headings stay in the Markdown. The app leaves them out of the card and topic comparison, so two lessons on the same day don't match just because of their date. A date written in an ordinary note is still visible.

The editor samples up to six eligible paragraphs per note and up to eight short class excerpts from up to three recent sessions. The sampler skips headings, generated references, fenced code, template tasks and the standard class date. A local MiniLM model compares 384-dimensional sentence vectors. The similarity score ranks possible matches. The current preview threshold is 0.48 and the automatic threshold is 0.65. These are heuristics for the bundled model. Differences in numbers, signs or selected qualifiers keep a semantic match in review. An explicit page title can also match independently.

An ordinary save waits for a pause. A completed class can add several strong connections, up to three generated references on a page. The app chooses an existing destination in this vault. A matching typed paragraph gets a reference alongside it. A recording-only match goes at the end. Aether also uses the end if placing a link earlier would move the paragraph you are typing in. Click **Why?** to read the matching excerpts. A recording or script chip opens the original class, with playback paused. The map includes every resolved saved link even on a page with more than twelve neighbours. The app never asks the language model to choose a filesystem path. Very long pages, ambiguous files, active source edits and changed files can delay or prevent a write.

If you quit or switch vaults during a comparison, Aether keeps up to 12 pending receipts on this Mac. They expire after 24 hours. A receipt uses hashes of the vault, page, file identity, class versions and saved bytes. It contains no paths or note text. Reopening the same vault lets Aether finish those checks. A changed or replaced file is skipped. The app leaves older, unrelated notes alone. Turning off automatic linking clears queued comparisons.

Automatic links can be wrong. Remove the generated reference to hide that suggestion for the page on this Mac. Use **Settings → On this Mac** to turn off automatic writes or change semantic matching. Use **Info → Connections** to restore hidden suggestions. File moves can affect path-based preferences. Existing links remain in the Markdown when you turn off matching.

## Getting an answer and testing your memory

Highlight a passage and press **⇧⌘J**. The tutor starts with just the selection. A question like “What acceleration does 12 N give a 4 kg trolley?” opens a calculator with those values filled in. The answer follows from a = F ÷ m. Drag the graph or move its slider to vary one quantity at a time. The entries, formula, result and plot move together. A ring marks your starting point and **Reset** takes you back to it. Choose a different input to hold the other values at their current settings. For a follow-up, try “What if the mass was 8 kg?” The tutor keeps 12 N, shows the previous result and recalculates the acceleration as 1.5 m/s². You can also say “Double the mass” or “Halve the force”. A new value needs a compatible unit. Short unit names and words such as “newtons” and “kilograms” both work. The calculator can open partway through a conversation in **Explain link**. Check the displayed equation, inputs and units before using the result. “Omega law” asks you to choose between angular speed ω and the symbol for ohms Ω.

**Quiz me** uses one question at a time. You can find it under a class brief, in Study Tutor or by typing the phrase in **⌘K**. It combines Question::Answer cards, recall toggles, sentences from the current note and selected passages from the class. It can add an application question from a matching lesson. Check the wording against the original answer. You decide whether to repeat a free-form question. A wrong choice on a multiple-choice question goes into the retry list.

On the map, **Explain link → Quiz these passages** asks you to explain the connection and compare your answer to the actual words in both notes. Where the passages are suitable, a follow-up hides a word or number from each source. The tutor keeps this quiz inside the current window. It reads only the two excerpts. **Back to explanation** restores the original explanation without running the model again.

The app prioritises missed questions and those due for another look. A first success puts a question behind new ones for one day. Later successes when due extend the interval up to 21 days. An explicit review remains available. This is a practice aid with no exam mark attached.

## Working on a large notebook

The editor keeps one parsed copy of the current page. It updates paragraph offsets, the heading outline and any embedded query positions when you type. A change that could alter a code fence, a line ending or the YAML header forces a fresh read. Large saved pages are indexed off the main thread. A completed scan only replaces the matching revision, so an older scan cannot replace a newer task list.

Small searches start on the CPU. On Apple silicon, sustained indexing can ask Core ML to use the Neural Engine after enough uncached passages have accumulated. Core ML chooses the hardware for each operation and can use the CPU. Repeating a search with no new passages can skip model loading entirely.

## What stays on your Mac

- Aether stores notes, boards and class files inside the vault. If you choose a synced folder, your provider may upload them. Recently Deleted also lives in the vault.
- The Mac app keeps its rebuildable SQLite search index in the user cache on each device. Older versions and the command-line tool can leave a hidden `.aether` index with private text in a vault. Class search uses a bounded in-memory cache while its sheet is open.
- Study Tutor works on this Mac. **Ask ChatGPT** is a separate online action. Check the exact text you send. See [how folders, browser research and ChatGPT work](Connections.md).
- The semantic cache uses passage hashes and vectors under the Mac cache directory. Treat embeddings as sensitive derived data. Writing preferences and dismissed suggestions are local to this Mac.
- The tutor uses Qwen3 0.6B for open questions and MiniLM for topic matching. Physics lessons use checked equations and fixed practice answers. General answers can contain mistakes. Inspect the passages or textbook link before relying on them. Related passages in the tutor are opt-in.
- Quiz history stores up to 512 question IDs with dates and intervals per vault. IDs use hashes of the page location and exact card content. Typed answers are never stored in the history. Turn off remembering or clear this vault’s history in **Settings → On this Mac**.
- Notes and model workers share a 3 GB operating target. Aether reserves space before the workers start and checks their combined usage during generation and speech recognition. Checks are sampled. Memory can spike between samples, and system services and external apps are outside this budget.
- Whisper base.en handles short dictation and class audio. Check names, technical terms and numbers. Get permission to record. Only use the microphone where recording is allowed.

## Where the lesson equations come from

The app opens the chosen section of OpenStax *College Physics 2e* only when you click its link. The explanations and examples are written for this app. The lessons cover [Newton’s second law](https://openstax.org/books/college-physics-2e/pages/4-3-newtons-second-law-of-motion-concept-of-a-system), [gravitational potential energy](https://openstax.org/books/college-physics-2e/pages/7-3-gravitational-potential-energy), [angular speed](https://openstax.org/books/college-physics-2e/pages/6-1-rotation-angle-and-angular-velocity), [Ohm’s law](https://openstax.org/books/college-physics-2e/pages/20-2-ohms-law-resistance-and-simple-circuits), [kinetic energy](https://openstax.org/books/college-physics-2e/pages/7-2-kinetic-energy-and-the-work-energy-theorem), [moments](https://openstax.org/books/college-physics-2e/pages/9-2-the-second-condition-for-equilibrium), [electrical power](https://openstax.org/books/college-physics-2e/pages/20-4-electric-power-and-energy) and [waves](https://openstax.org/books/college-physics-2e/pages/16-9-waves).
