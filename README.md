# Input Index

A visual library for collecting, searching and clipping references on Apple silicon Macs running macOS 26 or later.

## Install the private preview

[Download Input Index for Mac](https://github.com/lizzieoh/input-index/releases/download/v1.0.0-preview.2/Input-Index-Mac.zip) while signed in with repository access. Unzip it and move Input Index to Applications. Launch it once before using browser links. Media tools and visual search models are included. No Homebrew or setup script is needed.

This test build is ad hoc signed. macOS may block it until a Developer ID signed and notarized build is available.

## Collect from Chrome

In Input Index settings choose **Add browser bookmark**. Drag **Open in Input Index** to Chrome’s bookmarks bar. Click it on a page, approve opening the app, review the URL, then choose **Browse** and **Scan page**. This sends the address only. Login sessions stay in Chrome. If the page blocks the bookmark, paste its URL into the app.

The bookmark works without Developer Mode. Right-click capture requires the separate extension. Chrome-Store-Submission.zip is for the publisher. Before distribution, match the native host and manifest to the assigned store ID and test **Connect Chrome extension**.

## Storage and privacy

The desktop app stores its index, thumbnails and default originals under `~/Pictures/Input Index`. A custom folder holds new originals only. A synced folder follows its provider's policies. This preview keeps a separate library from older Clippings builds. An identical file already in the library is reused. Removing an entry and moving an original to Trash are separate actions. Trash can propagate to synced devices.

Chrome uses activeTab and scripting to inspect media on a page you invoke it on, contextMenus for right-click saves and nativeMessaging for the desktop handoff. The manifest key is a public key that keeps the unpacked extension ID stable. Selected URLs and page metadata go to the local bridge. The app requests source pages, candidate files and media from their hosts. Are.na scans contact its API. Source URLs may contain private query parameters. Figma pairing uses a local server on port 49382. No library data is included in this repository.

To uninstall, remove the bookmark, quit and remove the app. If connected, remove the extension and its native host file at `~/Library/Application Support/Google/Chrome/NativeMessagingHosts/app.inputindex.chrome.json`. Keep your library.

## Maintainers

Use Xcode 26, uv, Python 3, FFmpeg and Node on Apple silicon. Run `bash test/check.sh` and `bash build.sh`. The build fetches pinned CLIP files and checks their hashes. Extract dist/Input-Index-Mac.zip into .build/relocated and run `bash test/packaged.sh`.

Before a public launch, test on a clean Mac, sign and notarize the desktop distribution, review third-party branding and licensing, select a source license and complete Chrome Web Store review if store installation is desired.
