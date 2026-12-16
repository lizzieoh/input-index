# Input Index on Mac

The local build is for Apple silicon on macOS 26 or later. Keep the whole app together. Its runtime, ffmpeg, visual search models and Figma plugin are inside the bundle. The build is signed locally for testing. Public distribution still needs Apple Developer ID signing and notarization.

## Bring in references

Choose **Import files** with ⌘O, drop files from Finder or paste copied files into the grid. Originals stay at the source. Open **Import activity** to retry failed saves. A preview-only warning means the resolver could not establish a match. Open the image at its source and try again.

## Connect Chrome once

With the combined Mac and Chrome ZIP, run **Install.command** first. The installer registers the bridge. In Chrome, go to `chrome://extensions`, enable **Developer mode**, choose **Load unpacked** and select `~/Library/Application Support/Input Index/Chrome`. Wait for **Connected**. The test can be repeated from the extension’s options. You can now remove the download.

For separate downloads, follow these steps.

1. Put Input Index in its permanent location and open it.
2. In Chrome, load the unpacked extension from the extracted Chrome download. Keep its folder in place.
3. In Input Index settings, click **Connect Chrome extension**. This registers the bundled native host with the extension ID. Repeat after moving the app.
4. Use the extension or right-click an image. **Queued** means the app has received the request. Check **Import activity** for final results.

### If Chrome says “Native host has exited”

macOS can block Chrome from starting the bridge inside a protected folder such as Documents. Keep the app in `~/Applications`, open that copy, then choose **Connect Chrome extension** in its settings. Open the extension’s options in Chrome and click **Check again**. The page should say **Connected**.

If Chrome for Testing shows **Keychain Not Found**, click **Cancel**. The Input Index connection check does not require a keychain reset.

## Pair Figma

1. Choose **Figma plugin…** in Input Index to reveal the bundled manifest. In Figma Desktop, import that manifest as a development plugin once.
2. Open the file and page that should receive references. Run **Input Index • Live references**. Choose **Copy pairing code** in Input Index and paste it into the plugin.
3. Choose **Test connection** to check the queue without placing media. Choose **Start receiving** when ready for queued items to be placed. Close the plugin to stop.
4. Right-click a selection and choose **Queue for Figma**. **Queue for Figma** in settings also queues new saves while enabled. Unavailable items pause while other transfers continue. Reconnect their source and choose **Retry unavailable files**. Pair again after restarting the app.

## Use fal Agent

Select references and click the fal logo. Paste into the prompt with ⌘V or drag the stack. Each file is a separate attachment, in batches of up to 20. Clicking the logo with no selection opens the app and leaves the clipboard alone. The handoff does not submit a prompt.

**Copy original files** supplies individual attachments. **Copy canvas as PNG** gives you a single flattened image with your edits. A video on an exported board appears as a still. To copy a moving clip, select an interval in the video editor.
