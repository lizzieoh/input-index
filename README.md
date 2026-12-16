# Input Index

A Mac library for visual references. Collect images and videos from Chrome, find them by subject or mood, and arrange them on a canvas. Copy a still, a board or a trimmed clip into fal Agent, or send references to Figma.

[Download Input Index 1.0.2 for Mac + Chrome](https://github.com/lizzieoh/input-index/releases/download/v1.0.2/Input-Index-Mac-and-Chrome.zip) · [Release notes](https://github.com/lizzieoh/input-index/releases/tag/v1.0.2) · [SHA-256](https://github.com/lizzieoh/input-index/releases/download/v1.0.2/Input-Index-Mac-and-Chrome.zip.sha256)

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/screenshots/library.webp">
  <img src="docs/screenshots/input-index.gif" alt="Input Index zooms the gallery, finds people in motion, tags four references, arranges them on the canvas and sends the originals to a fal Agent draft and a Figma frame.">
</picture>

[Bulk download](docs/screenshots/bulk.gif) · [Try Off Season](https://github.com/lizzieoh/input-index/tree/main/docs/off-season#off-season)<br>
[Zoom](docs/screenshots/zoom.gif) · [LLM search](docs/screenshots/search.gif) · [Tag](docs/screenshots/tags.gif) · [Canvas](docs/screenshots/canvas.gif)<br>
[Paste into fal Agent](docs/screenshots/fal-agent.gif) · [Send to Figma](docs/screenshots/figma.gif)

*The library demo uses 16 images. Off Season adds 30 more. All were generated with Nano Banana 3 on fal. New libraries start empty.*

## Install the Mac and Chrome preview

Requires Apple silicon and macOS 26 or later. The ZIP includes the Mac app, local search models, media tools and Chrome extension. This preview is ad hoc signed and has no Apple notarization. macOS may block launch. Only approve software you trust.

### With a desktop agent

Give an agent that can operate your Mac and Chrome this prompt.

> Install Input Index from https://github.com/lizzieoh/input-index/releases/tag/v1.0.2 on my Mac and in Chrome. Download the Mac-and-Chrome ZIP and verify its SHA-256 against the release checksum. Follow INSTALL.md, add a Desktop shortcut and confirm Chrome says Connected. Leave security approvals to me.

### By hand

1. Extract the download. Open **Install.command** inside **Input Index Setup**. It installs the app in `~/Applications`, adds a Desktop shortcut and registers the Chrome bridge.
2. In Chrome, open `chrome://extensions`. Enable **Developer mode** and choose **Load unpacked**. Press **⌘⇧G** and select `~/Library/Application Support/Input Index/Chrome`.
3. Wait for **Connected**. Keep that Chrome folder in place. You can now discard the download.

Read the [connection guide](CONNECTING.md) for Figma, fal Agent and Chrome setup. Run `./Install.command --verify` from the setup folder to check the installed files and local bridge.

## Collect from Chrome

Right-click an image and choose **Save full size to Input Index**, or open the extension to select several items. Check **Import activity** in the app for results. The original must be accessible from the source site.

### Download a collection

Open [Off Season](https://github.com/lizzieoh/input-index/tree/main/docs/off-season#off-season) in Chrome. Choose **Save to Input Index** from the extensions menu. Review the **Smart** selection, deselect any site icons and click **Save full size · 30**.

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/screenshots/bulk.webp">
  <img src="docs/screenshots/bulk.gif" alt="The Chrome extension scans Off Season. After a site icon is deselected, Input Index downloads 30 full-size images and displays all 30 in the Mac library.">
</picture>

The previews are 300 pixels on the long edge. In this test all 30 saved files matched the original JPEGs byte for byte. The recording speeds up the download.

To repeat the connection check, open **Details → Extension options** in Chrome. If you move the app, choose **Connect Chrome extension** in Input Index settings, then check again.

### Bookmark alternative

In Input Index settings choose **Add browser bookmark**. Drag **Open in Input Index** to Chrome’s bookmarks bar. Click it on a page, approve opening the app, review the URL, then choose **Browse** and **Scan page**. This sends the address only. Login sessions stay in Chrome. If the page blocks the bookmark, paste its URL into the app.

The bookmark works without Developer mode.

## Build a reference board

In the demo, the Mac’s on-device language model expands **people in motion** to include **dynamic**, **energetic** and **active**. Click the bookmark to save a search in the sidebar. Select several images and click the tag icon to label them together.

Select images and press **C** to collect them on the canvas. Drag a corner to resize a reference or use the handle above it to rotate it.

![The dark Input Index library beside a white canvas with two action photographs and two posters. The runner poster is selected and rotated.](docs/screenshots/canvas.webp)

Choose **Copy → Copy canvas as PNG** to paste the board into fal Agent. Choose **Copy → Copy original files** to paste individual references, or **Export** to save the whole board as a PNG.

To send the originals directly from the library, select them and click the **fal** logo. Press **⌘V** in the fal Agent prompt to attach them individually. For Figma, start the [paired plugin](CONNECTING.md#pair-figma) in the destination file and click the **Figma** logo in Input Index.

## Storage and privacy

The desktop app stores its index, thumbnails and default originals under `~/Pictures/Input Index`. A custom folder holds new originals only. A synced folder follows its provider's policies. This preview keeps a separate library from older Clippings builds. An identical file already in the library is reused. Removing an entry and moving an original to Trash are separate actions. Trash can propagate to synced devices.

Chrome uses activeTab and scripting to inspect media on a page you invoke it on, contextMenus for right-click saves and nativeMessaging for the desktop handoff. The manifest key is a public key that keeps the unpacked extension ID stable. Selected URLs and page metadata go to the local bridge. The app requests source pages, candidate files and media from their hosts. Are.na scans contact its API. Source URLs may contain private query parameters. Figma pairing uses a local server on port 49382. No library data is included in this repository.

To uninstall, quit the app and remove its shortcut, app and any bookmark. If connected, remove the Chrome extension, its installed Chrome folder and its native host file at `~/Library/Application Support/Google/Chrome/NativeMessagingHosts/app.inputindex.chrome.json`. Keep your library.

## Local MCP server

The optional [Input Index MCP server](MCP/README.md) lets Codex search and preview references, check for duplicates, browse a public Are.na channel and queue new images or X videos through the desktop app.

## Maintainers

Use Xcode 26, uv, Python 3, FFmpeg and Node on Apple silicon. Run `bash test/check.sh` and `bash build.sh`. The build fetches pinned CLIP files and checks their hashes. It also creates `dist/Input-Index-Mac-and-Chrome.zip` with an adjacent SHA-256 file and prompt. Rebuild the combined kit from an existing Mac release with `python3 packaging/agent_kit.py`.

Run `python3 test/agent_kit.py --media` for an isolated install and media tests. Add `--chrome` with playwright-core and its Chrome for Testing installed to check the extension in a disposable profile. The tests use temporary folders and skip launching the desktop window.

The preview uses an unpacked extension. The Chrome Web Store submission ZIP is a separate publisher artifact. Store distribution requires checking the assigned extension ID against the native host.
