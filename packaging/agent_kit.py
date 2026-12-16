"""Build both Chrome downloads and the combined offline preview from the release Mac ZIP."""
import base64
import hashlib
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
DIST = ROOT / "dist"
SOURCE = ROOT / "packaging/agent-kit"
CHROME = ("icon16.png", "icon32.png", "icon48.png", "icon128.png",
          "manifest.json", "popup.html", "popup.js", "worker.js", "scan.js",
          "check.html", "check.js")
MAC_ZIP = "Input-Index-Mac.zip"
CHROME_ZIP = "Input-Index-Chrome.zip"
STORE_ZIP = "Chrome-Store-Submission.zip"
KIT = "Input-Index-Mac-and-Chrome.zip"


def digest(path):
    sha = hashlib.sha256()
    with path.open("rb") as file:
        for block in iter(lambda: file.read(1024 * 1024), b""):
            sha.update(block)
    return sha.hexdigest()


def hashes(directory, names):
    return "".join(f"{digest(directory / name)}  {name}\n" for name in names)


def require(condition, message):
    if not condition:
        raise ValueError(message)


def build(work):
    setup = work / "Input Index Setup"
    payload = setup / "Payload"
    extension = payload / "Chrome"
    extension.mkdir(parents=True)
    with ZipFile(DIST / MAC_ZIP) as mac:
        for member in mac.namelist():
            path = Path(member)
            require(path.parts[0] == "Input Index.app" and ".." not in path.parts
                    and not {".env", ".git", ".DS_Store", "legacy-library", ".library.json",
                             "Inbox3", ".thumbs"}.intersection(path.parts),
                    f"Unexpected Mac archive entry: {member}")
    subprocess.run(["/usr/bin/ditto", "-x", "-k", DIST / MAC_ZIP, payload], check=True)
    app = payload / "Input Index.app"
    subprocess.run(["/usr/bin/codesign", "--verify", "--strict", "--deep", app], check=True)
    contents = app / "Contents"
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    require(info["CFBundleIdentifier"] == "app.inputindex.desktop"
            and info["CFBundleExecutable"] == "InputIndex", "Expected the distributable Mac app")

    for file in CHROME:
        shutil.copyfile(ROOT / "Chrome" / file, extension / file)
    manifest = json.loads((extension / "manifest.json").read_text())
    key = base64.b64decode(manifest["key"], validate=True)
    extension_id = "".join(chr(ord("a") + int(c, 16)) for c in hashlib.sha256(key).hexdigest()[:32])
    require(extension_id == (contents / "Resources/extension-id.txt").read_text().strip()
            == (ROOT / "extension-id.txt").read_text().strip(), "Extension and app IDs disagree")
    require(manifest["options_page"] == "check.html" and "nativeMessaging" in manifest["permissions"],
            "Missing Chrome connection check")
    require(manifest["version"] == info["CFBundleShortVersionString"], "Version mismatch")
    fields = {"@EXECUTABLE_SHA@": digest(contents / "MacOS/InputIndex"),
              "@EXTENSION_ID@": extension_id, "@CHROME_HASHES@": hashes(extension, CHROME).rstrip()}
    for file in ("Install.command", "INSTALL.md", "AGENT-PROMPT.txt"):
        text = (SOURCE / file).read_text()
        for field, value in fields.items():
            text = text.replace(field, value)
        (setup / file).write_text(text)
    (setup / "Install.command").chmod(0o755)
    subprocess.run(["/bin/bash", "-n", setup / "Install.command"], check=True)

    env = {**os.environ, "COPYFILE_DISABLE": "1"}
    subprocess.run(["/usr/bin/zip", "-Xq", work / CHROME_ZIP, *CHROME],
                   cwd=extension, env=env, check=True)
    shutil.copyfile(work / CHROME_ZIP, work / STORE_ZIP)
    subprocess.run(["/usr/bin/zip", "-1Xqr", work / KIT, setup.name], cwd=work, env=env, check=True)
    subprocess.run(["/usr/bin/unzip", "-tq", work / KIT], check=True)
    for name in (KIT, CHROME_ZIP, STORE_ZIP):
        (work / name).replace(DIST / name)
    sums = hashes(DIST, [MAC_ZIP, STORE_ZIP, CHROME_ZIP, KIT])
    (DIST / "SHA256SUMS").write_text(sums)
    (DIST / (KIT + ".sha256")).write_text(sums.splitlines()[-1] + "\n")
    # Only the separate handoff can include the digest of the finished archive.
    checksum = sums.splitlines()[-1].split()[0]
    prompt = (setup / "AGENT-PROMPT.txt").read_text()
    (DIST / "AGENT-PROMPT.txt").write_text(
        prompt.replace("unzip it", f"verify its SHA-256 is {checksum} before unzipping it"))
    print(f"Input Index {manifest['version']} · {extension_id}\n{DIST / KIT}")


if __name__ == "__main__":
    (ROOT / ".build").mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="agent-kit.", dir=ROOT / ".build") as folder:
        build(Path(folder))
