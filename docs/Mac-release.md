# Aether Omni for macOS

Download the ZIP for your processor from [GitHub Releases](https://github.com/12kareem2323-png/aether-omni/releases). Use **Apple silicon** (arm64) for M-series Macs or **Intel** (x86_64) for Intel Macs. Both builds target macOS 15 or later.

The preview is ad hoc signed. Apple has not notarised it. Gatekeeper may block a downloaded copy. A matching checksum verifies that the bytes match the release. It does not establish an Apple-verified developer identity. If your Mac requires notarised software, use a local source build instead of disabling security protections.

[Follow the Mac tutorial](https://12kareem2323-png.github.io/aether-omni/guides.html#mac) · [See all nine guides](Device-guides.md)

## Open your first notebook

1. Unzip the Mac app for your processor. Start Aether and try the starter notebook. You can use **Help → Beam Lab** with a notebook open.
2. To try the [three linked notes](https://github.com/12kareem2323-png/aether-omni/releases/download/v0.12.0/Aether-Beam-Lab.zip), unzip the sample, choose **Open Vault** and select the **Beam Lab** folder. Leave the drawing and its companion files in place. The **Mechanics** folder should show three notes.
3. If **Opening your notes…** stays on screen, check whether macOS is waiting for your decision about access to that folder. Only allow access to a location you want Aether to use. If the folder is stored in the cloud, make sure it’s available offline in Finder. Use **Open Vault** to select the folder again.
4. If you prefer to keep the app out of Documents, try the [browser notebook](https://12kareem2323-png.github.io/aether-omni/#notebook) or the starter notebook. Keep a backup before opening your own files with a preview build.

## Check an archive

Put the ZIP and the matching `.sha256` file from [the release](https://github.com/12kareem2323-png/aether-omni/releases/tag/v0.12.0) together. In Terminal, open that folder and run the command for your Mac. Keep the original filenames. If the result does not say `OK`, stop and check the two files.

**Apple silicon**

```sh
shasum -a 256 -c Aether-Omni-0.12.0-build-41-macOS-arm64.zip.sha256
```

**Intel**

```sh
shasum -a 256 -c Aether-Omni-0.12.0-build-41-macOS-x86_64.zip.sha256
```

After a match, extract into a new folder. This example uses Apple silicon. For Intel, replace `arm64` with `x86_64` in the filename and the architecture argument below.

```sh
ditto -x -k Aether-Omni-0.12.0-build-41-macOS-arm64.zip ./Aether-check
codesign --verify --deep --strict --verbose "Aether-check/Aether Omni.app"
```

From the source checkout, you can also run the same read-only verification as the release builder. Set the architecture to match your download.

```sh
python3 scripts/verify_mac_release.py --arch arm64 "/path/to/Aether Omni.app"
```

It checks the bundle identifier, executable dependencies and minimum macOS version, the architecture of every native component, runtime paths, signature integrity, the icon, privacy descriptions, weight hashes, vocabulary and notices. The script rejects external symlinks and development files. It does not start Aether or send any files online.

## Build a local copy

Use stable Rust, Swift 6, a macOS 26 SDK or newer, Python 3, CMake and Git. See the [repository setup](../README.md). Use an empty build destination. The first build fetches the model packages whose revisions and checksums are pinned in `scripts/stage_mac_assistant.py`. The models run on the Mac after installation.

```sh
scripts/build_mac_demo.sh "$HOME/Applications/Aether Omni Local.app"
scripts/test_mac_notes.sh "$HOME/Applications/Aether Omni Local.app"
```

### Check the Intel build on Apple silicon

Run these commands in a native shell on an Apple silicon Mac with Rosetta available. Use a new output name and the same build cache for both commands.

```sh
rustup target add x86_64-apple-darwin
AETHER_MAC_ARCH=x86_64 scripts/build_mac_demo.sh "$HOME/Applications/Aether Omni Intel Check.app"
scripts/test_mac_notes.sh "$HOME/Applications/Aether Omni Intel Check.app"
```

The test script reads the app's CPU architecture, selects the matching Swift bindings and links against the libraries in that bundle. Swift runs natively. The Intel tests and model workers run through Rosetta. You can also pass the extracted app from the matching release ZIP after building its bindings locally. The `--no-models` test always builds for the host Mac.

Rosetta checks compatibility. Measure speed and battery life on a physical Intel Mac.

### Check a release before publishing

Run the following from the repository root with the two Mac ZIPs, their checksums, the two sample archives, the two tutorial videos and captions in the same folder. This also checks the sizes printed on the website against the ZIPs, in decimal megabytes.

```sh
python3 tests/web/release_links.py --archives /path/to/release-folder
```

### Signing and notarisation

The builder verifies each runtime, the board helper and the app. With no signing identity it uses ad hoc signatures. If you have a registered **Developer ID Application** certificate, supply its label or SHA-1 fingerprint through `AETHER_SIGN_IDENTITY`. The builder then signs inner components first and checks hardened runtime and secure timestamps throughout. Never put a private key or password into the repo.

Developer ID signing and notarisation are separate. A distributor with an enrolled Apple account must submit the resulting archive with Apple's notary service, wait for acceptance, staple and validate the ticket on the app, repackage it, and verify the exact final ZIP before claiming notarisation. Run `scripts/verify_mac_release.py` with `--require-developer-id` to reject a local signature. This flag alone does not validate a notarisation ticket.

## Test a class without sharing a vault

Start with a disposable folder and a short practice note. Save, close, reopen and check the Markdown. Try a question that has an answer in the note, open the source, then try a question outside the folder. Use a generic term for a separate Google search. A web search sends the search term to the selected provider. Opening a result contacts that site.

An exported web page contains visible text. Metadata, local file destinations, external image loads and live query blocks are excluded. Pasted addresses, visible link labels, code examples and personal details in the body remain visible. Inspect the preview. Web links and saved board snapshots are separate opt-ins. Save writes a standalone HTML file on your Mac. No vault is uploaded when the app or website is published.
