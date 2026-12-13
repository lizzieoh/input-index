# Input Index

Collect visual references from Chrome, browse them in a compact Mac library and arrange selections on a canvas.

[Mac preview](https://github.com/lizzieoh/input-index/releases/download/v1.0.0-preview.1/Input-Index-Mac.zip) · [Chrome companion](https://github.com/lizzieoh/input-index/releases/download/v1.0.0-preview.1/Input-Index-Chrome.zip) · [Checksums](https://github.com/lizzieoh/input-index/releases/download/v1.0.0-preview.1/SHA256SUMS)

**Private preview** · Apple silicon · macOS 26 or later · Google Chrome. Sign in with a GitHub account that has access. This build is ad-hoc signed and unnotarized. macOS may block it. Build from the reviewed source if necessary. The Chrome ZIP is for developer mode and requires the Mac app.

## Install

1. Install [Homebrew](https://brew.sh) in its default Apple silicon location. Extract the Mac archive and move the entire folder to a permanent location.
2. Review and run **Setup.command** beside the app. It installs missing Python 3.12, FFmpeg and Node tools with Homebrew, sets up yt-dlp in a dedicated environment and registers the Chrome native messaging host for this user. Keep the app in place or rerun setup after moving it.
3. Launch **Input Index.app**. To change the save folder, open the sliders at top right and choose **Save new originals to → Choose…**. Existing originals stay put.
4. Extract the Chrome ZIP. Open `chrome://extensions`, enable **Developer mode**, choose **Load unpacked**, and select the **Chrome** folder containing manifest.json. Pin **Save to Input Index**. Keep the folder after installation.
5. On a normal web page, open the extension, review the selection and save. Check the library for completed imports or errors. Browser-internal pages, protected streams and some sign-in-only media are unsupported. Only collect media you have permission to save.

## Use

- Click a thumbnail for dimensions, format and a source link. Click more to toggle selections, Shift-click a range, or press Space to preview.
- Search by keyword or combine a subject with a format, such as `graphic + gif`. Bookmark a query to save it in the sidebar.
- Choose **Collect** to add references to the canvas. Drag selections to fal Agent for a file handoff or queue them for the companion Figma development plugin. Import its manifest via the Figma plugin button in settings, copy the pairing code and paste it into the plugin. These apps are optional.
- For optional semantic search, run `./Setup.command --visual-search` in Terminal from the extracted Mac folder and restart. This installs Python dependencies and downloads about 156 MB of checksum-verified [CLIP weights and tokenizer](https://huggingface.co/Xenova/clip-vit-base-patch32). Indexing runs locally. Query expansion depends on Apple Intelligence availability.

## Data and permissions

The desktop app stores its index, thumbnails and default originals under `~/Pictures/Input Index`. A custom folder holds new originals only. A synced folder follows its provider's policies. This preview keeps a separate library from older Clippings builds. An identical file already in the library is reused. Removing an entry and moving an original to Trash are separate actions. Trash can propagate to synced devices.

Chrome uses activeTab and scripting to inspect media on a page you invoke it on, contextMenus for right-click saves and nativeMessaging for the desktop handoff. The manifest key is a public key that keeps the unpacked extension ID stable. Selected URLs and page metadata go to the local bridge. The app requests source pages, candidate files and media from their hosts. Are.na scans contact its API. Source URLs may contain private query parameters. Figma pairing uses a local server on port 49382. No library data is included in this repository.

To uninstall, remove the extension, quit Input Index and remove the extracted app folder. Remove the native host file at `~/Library/Application Support/Google/Chrome/NativeMessagingHosts/app.inputindex.chrome.json`. Runtime and optional models are under `~/Library/Application Support/Input Index`. Preserve your library and any pending imports.

## Build and check

Use Xcode 26 with the macOS 26 SDK, Apple silicon, Python 3.12, FFmpeg and Node. Run `./test/check.sh` and `./build.sh` from the repository root. The build creates both ZIPs and SHA256SUMS under dist. Extract the Mac ZIP before running setup. Do not distribute a Developer ID certificate, private key or local library with a build.

Before a public launch, test on a clean Mac, sign and notarize the desktop distribution, review third-party branding and licensing, select a source license and complete Chrome Web Store review if store installation is desired.
