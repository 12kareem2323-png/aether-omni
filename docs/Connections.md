# Using Aether with your other tools

A new notebook can be a local folder. Writing, drawing, the map, transcription and Study Tutor all work without an account. Here is what changes when you connect another service.

## Use a synced folder on a Mac

1. Sign in to Google Drive for desktop, OneDrive or Dropbox on your Mac, or enable iCloud Drive. Make a folder for this notebook in Finder. Choose **Keep Downloaded** or the provider’s equivalent and wait until the files are available offline.
2. In Aether, open **Linked folders**. Choose your provider and account, then a notebook folder. You can also drag the folder from Finder, or paste a local path and choose **Review**. A shared web address won’t work here.
3. Check the full location and page count. **Link and open** edits that folder directly. **Forget shortcut** removes a shortcut on this Mac and keeps the files.

If you have two different copies of a notebook, review the second folder and choose **Compare notes**. Check the list of differences, then choose **Save combined copy** outside both folders. Aether keeps a single copy of matching files and adds “(other)” to the second version of a conflicting note. A file present on only one side travels into the result, even if you deleted it from the other copy. This is a one-time comparison of Markdown files. Check links and move any attachments separately. No edits or deletions are applied to either original. A synced destination may upload the result.

To move an existing local notebook, start with it open. Choose **Copy this notebook**, select the destination and check **Review files**. The default copy contains Markdown. You can include supported images, PDFs and boards from `_assets` and canvas files. Hidden data, symlinks, recording folders and unsupported attachments stay behind. Links to skipped files can break. **Copy to new folder** makes a separate copy and leaves the original alone. **Open copy** switches to the copy.

Your provider can upload files in its folder, including new recordings and deleted items kept there for recovery. Aether uses the installed sync client. It cannot promise a cloud upload has finished or resolve every simultaneous edit. Let one device finish syncing before editing on another. Keep a separate backup. Switching folders waits for recording or dictation to finish. The Mac app builds its search cache outside the notebook.

## Ask ChatGPT about your notes

1. Install the [official Codex CLI](https://developers.openai.com/codex/cli/) if neither it nor the supported Codex app helper is installed. Aether looks for `codex` in `/usr/local/bin`, `/opt/homebrew/bin` and the Codex application in `/Applications`.
2. Choose **Ask ChatGPT**. Select the pages you need, up to five. The active note starts selected. **Clear** lets you ask without sharing any pages.
3. Choose **Study guide**, **Quiz me**, **Compare** or **Explain simply**, or write your question. Open **Review message**. Read and edit the full text, including titles, names, links and any pasted transcripts. Long passages may be shortened. No attached files or audio are included.
4. Use **Connect ChatGPT** to sign in through the official browser flow. Use an account and plan that support Codex. Aether uses a separate Codex profile and requests Keychain storage. Never paste passwords, tokens or API keys into a question.
5. **Send to ChatGPT** sends the reviewed message to OpenAI under your account. Usage limits and your institution’s policies apply. Stopping a reply cannot recall a message already sent. **Save as new note** creates a draft you can check against the originals. Disconnect in **Settings → ChatGPT**.

Aether asks the [Codex app server](https://developers.openai.com/codex/app-server/) for a temporary read-only conversation in an empty folder. It does not give the conversation a notebook directory. The client checks the reported settings before sending. The account connection still needs internet access. For private study, keep using **Study Tutor** or **Search** locally.

## Find and cite a passage in a web page

Press **⌥⌘B**. Opening an address or searching Google or Scholar contacts that service. **Ask page** looks for a passage on the loaded page or in your selection on the Mac. It does not submit your follow-up question to the site. Read the exact quote, then use **Clip quote** or **Save as note**. Some pages and embedded viewers expose little or no readable text.

## Follow connections

In **Vault Map** select **Brain** or **Network**. Solid paths show saved links. Dotted lines show possible matches for the active note when topic matching is on. Choose **1 hop** to see neighbours and **2 hops** to include the next set of pages. **Layers** lets you separate saved links, matches and theme suggestions. Use the searchable list for keyboard navigation. Dragging a point changes its position in the view. Editing a link changes the Markdown.
