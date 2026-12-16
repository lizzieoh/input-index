#!/bin/bash
# Per-user preview installer. The release builder fills in the hash and ID fields.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
umask 077
unset CDPATH
cd "$(dirname "$0")"
fail() { printf 'Input Index: %s\n' "$*" >&2; exit 1; }

verify=0
launch=1
shortcut=1
for arg in "$@"; do
  case "$arg" in
    --verify) verify=1; launch=0 ;;
    --no-open) launch=0 ;;
    --no-desktop) shortcut=0 ;;
    *) fail 'Usage: ./Install.command [--no-open] [--no-desktop] or ./Install.command --verify' ;;
  esac
done
[[ "$(uname -s)" == Darwin ]] || fail 'This preview requires a Mac.'
[[ "$(uname -m)" == arm64 || "$(sysctl -in sysctl.proc_translated 2>/dev/null || true)" == 1 ]] || fail 'This preview requires Apple silicon.'
os=$(sw_vers -productVersion)
[[ "${os%%.*}" -ge 26 ]] || fail 'This preview requires macOS 26 or later.'
[[ "$EUID" != 0 && "$HOME" == /* && "$HOME" != / && -d "$HOME" ]] || fail 'Run as the Mac user who uses Chrome, without sudo.'

app="$HOME/Applications/Input Index.app"
support="$HOME/Library/Application Support"
extension="$support/Input Index/Chrome"
name=app.inputindex.chrome
host="$support/Google/Chrome/NativeMessagingHosts/$name.json"
bridge="$app/Contents/Resources/chrome-bridge"
id='@EXTENSION_ID@'
origin="chrome-extension://$id/"
desktop="$HOME/Desktop/Input Index.app"
exists() { [[ -e "$1" || -L "$1" ]]; }

verify_app() {
  local target="$1"
  [[ -d "$target" && ! -L "$target" && -x "$target/Contents/Resources/chrome-bridge" ]] || return 1
  [[ "$(plutil -extract CFBundleIdentifier raw "$target/Contents/Info.plist")" == app.inputindex.desktop ]] || return 1
  [[ "$(cat "$target/Contents/Resources/extension-id.txt")" == "$id" ]] || return 1
  (cd "$target" && printf '%s  Contents/MacOS/InputIndex\n' '@EXECUTABLE_SHA@' | shasum -a 256 -c --status -) || return 1
  codesign --verify --strict --deep "$target"
}
verify_extension() {
  [[ -d "$1" && ! -L "$1" ]] || return 1
  [[ -z "$(find "$1" -type l -print -quit)" ]] || return 1
  (cd "$1" && shasum -a 256 -c --status - <<'FILES'
@CHROME_HASHES@
FILES
  )
}
verify_host() {
  local file="$1"
  [[ -f "$file" && ! -L "$file" &&
     "$(plutil -extract name raw "$file")" == "$name" &&
     "$(plutil -extract path raw "$file")" == "$bridge" &&
     "$(plutil -extract type raw "$file")" == stdio &&
     "$(plutil -extract allowed_origins raw -expect array "$file")" == 1 &&
     "$(plutil -extract allowed_origins.0 raw "$file")" == "$origin" ]]
}

if [[ "$verify" == 0 ]]; then
  echo 'Checking the app and Chrome files…'
  verify_app 'Payload/Input Index.app' || fail 'The packaged app failed verification. Get a fresh copy.'
  verify_extension Payload/Chrome || fail 'The packaged extension failed verification. Get a fresh copy.'

  # Never replace a different release, another app, or a custom registration.
  if exists "$app"; then verify_app "$app" || fail "A different app or version is already at $app. Nothing was replaced."; fi
  if exists "$extension"; then verify_extension "$extension" || fail "A different extension is already at $extension. Nothing was replaced."; fi
  if exists "$host"; then verify_host "$host" || fail "A different Chrome registration exists at $host. Nothing was replaced."; fi

  mkdir -p "$HOME/Applications" "$(dirname "$extension")" "$(dirname "$host")"
  stage=$(mktemp -d "$HOME/Applications/.input-index.XXXXXXXX")
  trap 'rm -rf "$stage"' EXIT
  if ! exists "$app"; then
    ditto 'Payload/Input Index.app' "$stage/Input Index.app"
    verify_app "$stage/Input Index.app" || fail 'The copied app failed verification.'
    mv -n "$stage/Input Index.app" "$app"
  fi
  if ! exists "$extension"; then
    ditto Payload/Chrome "$stage/Chrome"
    verify_extension "$stage/Chrome" || fail 'The copied extension failed verification.'
    mv -n "$stage/Chrome" "$extension"
  fi
  if ! exists "$host"; then
    config="$stage/$name.json"
    plutil -create xml1 "$config"
    plutil -insert name -string "$name" "$config"
    plutil -insert description -string 'Input Index for Chrome' "$config"
    plutil -insert path -string "$bridge" "$config"
    plutil -insert type -string stdio "$config"
    plutil -insert allowed_origins -array "$config"
    plutil -insert allowed_origins.0 -string "$origin" "$config"
    plutil -convert json "$config"
    verify_host "$config" || fail 'Could not create the Chrome registration.'
    mv -n "$config" "$host"
  fi
  if [[ "$shortcut" == 1 && -d "$HOME/Desktop" ]]; then
    if ! exists "$desktop"; then
      ln -s "$app" "$desktop" || echo 'Skipped the Desktop shortcut. Open the app from Applications.'
    elif [[ "$(readlink "$desktop" || true)" != "$app" ]]; then
      echo 'Left the existing Desktop item untouched.'
    fi
  fi
fi

verify_app "$app" || fail "Check the installed app at $app."
verify_extension "$extension" || fail "Check the installed Chrome files at $extension."
verify_host "$host" || fail "Check the Chrome registration at $host. In Input Index settings choose Connect Chrome extension."
printf 'Mac app verified: %s\nChrome folder verified: %s\n' "$app" "$extension"
if [[ "$launch" == 1 ]]; then
  open "$app" || fail 'The files are in place. macOS may need your approval to open the app. See INSTALL.md.'
fi

# Check only a fresh job ID. This does not import anything or require an open tab.
if ! "$app/Contents/Resources/Runtime/bin/python3.12" -I -B - "$bridge" "$origin" <<'PYTHON'
import json, struct, subprocess, sys, uuid
request = json.dumps({"action": "status", "job": str(uuid.uuid4())}).encode()
try:
    reply = subprocess.run(sys.argv[1:], input=struct.pack("=I", len(request)) + request,
                           stdout=subprocess.PIPE, check=True, timeout=15).stdout
    if (len(reply) < 4 or struct.unpack("=I",reply[:4])[0] != len(reply)-4
            or json.loads(reply[4:]).get("ok") is not True):
        raise ValueError("Unexpected native reply")
except (OSError, ValueError, subprocess.SubprocessError) as exc:
    sys.exit(str(exc))
PYTHON
then
  fail 'Files installed, but the local bridge did not respond. Open the Mac app, check any macOS prompts, then run ./Install.command --verify.'
fi
printf 'Local bridge verified. Check the extension separately in Chrome.\n'
if [[ "$launch" == 1 ]]; then
  open -R "$extension" || true
  printf 'In Chrome, go to chrome://extensions and choose Developer mode, then Load unpacked.\nSelect %s\n' "$extension"
fi
printf 'Confirm "Connected" in Extension options or at %scheck.html\n' "$origin"
