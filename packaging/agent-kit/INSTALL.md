# Input Index · Mac + Chrome

For Apple silicon Macs running macOS 26 or later with Google Chrome. The Mac app includes its media tools and local search models. No account, developer tools, administrator password or access to the source repository is needed.

**Using a desktop agent?** Give it the text in `AGENT-PROMPT.txt` and the location of this download. It needs local file access and the ability to operate Chrome. If the agent can only use a terminal, it can finish the Mac installation and leave the browser step to you.

## 1. Install the Mac app

Use a copy from a trusted source. This preview uses an ad hoc signature and has no Apple notarization. The installer checks the build for changes. Those checks cannot establish who sent the ZIP.

1. Extract the entire ZIP. Keep the setup folder together. Leave the contents of `Payload` in place.
2. Double-click **Install.command** in Finder or run `./Install.command` from the extracted **Input Index Setup** folder as the signed-in user. Never use sudo. The installer opens the app and reveals the installed Chrome folder in Finder.
3. Confirm the Input Index window opens. Look for **Local bridge verified** in the output. If macOS requires approval, leave the decision to the Mac owner. Only proceed if they trust the source and macOS allows it. [Apple’s guidance](https://support.apple.com/en-us/102445) covers these prompts. Keep Gatekeeper and quarantine intact.

For a manual installation, copy the app from `Payload` into `~/Applications` and the entire `Chrome` folder into `~/Library/Application Support/Input Index`. Create the parent folders if needed. Keep any existing versions intact. Open the installed app and choose **Connect Chrome extension** in Settings before continuing.

## 2. Finish in Chrome

Use the recipient’s intended Chrome profile. The installer prepares these files but Chrome loads the extension through its own interface.

1. Enter `chrome://extensions` in Chrome. Use **Developer mode** and **Load unpacked** as described in [Chrome’s installation guide](https://developer.chrome.com/docs/extensions/get-started/tutorial/hello-world#load-unpacked). Respect any organization policy or approval prompt. Do not edit Chrome preferences or policies.
2. In the folder picker, press **⌘⇧G**, paste the path below, press Return, then select that folder.

   ```text
   ~/Library/Application Support/Input Index/Chrome
   ```

   Use this permanent folder even if the download is still open. If **Save to Input Index** is already enabled from this exact path, use **Reload**. If a different copy is installed, check with the owner before replacing it.
3. Confirm **Save to Input Index** is enabled with ID `@EXTENSION_ID@`. On first install the connection check opens automatically. To reopen it, use **Details → Extension options** or enter `chrome-extension://@EXTENSION_ID@/check.html` in Chrome.
4. Wait for **Connected**. This sends a local status request without saving media. On failure, open **Input Index → Settings → Connect Chrome extension** and choose **Check again**. If Chrome blocks unpacked extensions, report the browser step as blocked. Never claim both parts are installed based on the terminal check alone.

The agent should report whether the Mac window opened and whether Chrome showed **Connected**. Once both pass, the setup folder and ZIP can be discarded. Keep the installed files in place. Right-click an image on a web page to use **Save full size to Input Index**.

## Paths and troubleshooting

- The app lives in `~/Applications/Input Index.app`. The Desktop shortcut points to it. Pass `--no-desktop` to skip that shortcut. Existing Desktop items are preserved.
- The [Chrome native messaging registration](https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging) lives at `~/Library/Application Support/Google/Chrome/NativeMessagingHosts/app.inputindex.chrome.json`. Only the extension ID above is listed.
- Run `./Install.command --verify` to check the installed app, extension files, registration and local bridge without opening windows. A repeat install can restore missing components. If another build occupies a destination, preserve it and ask the owner before moving anything.
- The extension uses the current tab when invoked, right-click menus and the local bridge. Collecting requests source pages and files from their hosts. New libraries default to `~/Pictures/Input Index`. No starter library or service credentials are required.
- To uninstall, remove **Save to Input Index** in Chrome, quit Input Index and remove only the installed app, its Desktop shortcut, the permanent Chrome folder above and the registration file. Keep the library and the rest of Application Support.
