"""Extract the delivered ZIP and exercise the installer in a temporary Mac home."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
DIST = ROOT / "dist"
ZIP = "Input-Index-Mac-and-Chrome.zip"


def exercise(work, options):
    home = work / "Example Mac"
    desktop = home / "Desktop"
    library = home / "Pictures/Input Index/.library.json"
    application = home / "Applications/Input Index.app"
    support = home / "Library/Application Support"
    host = support / "Google/Chrome/NativeMessagingHosts/app.inputindex.chrome.json"
    chrome = support / "Input Index/Chrome"
    shortcut = desktop / application.name
    desktop.mkdir(parents=True)
    library.parent.mkdir(parents=True)
    library.write_text("preserve this test library")
    setup = work / "Downloads/Input Index Setup"
    env = dict(os.environ, HOME=str(home), TMPDIR=str(work))
    subprocess.run(["/usr/bin/shasum", "-a", "256", "-c", ZIP + ".sha256"], cwd=DIST, check=True)
    assert (DIST / (ZIP + ".sha256")).read_text().split()[0] in (DIST / "AGENT-PROMPT.txt").read_text()
    subprocess.run(["/usr/bin/ditto", "-x", "-k", DIST / ZIP, setup.parent], check=True, env=env)
    installer = setup / "Install.command"

    def run(*args, expect_failure=None):
        result = subprocess.run([installer, *args], cwd=home, env=env, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, text=True, timeout=150)
        if expect_failure:
            assert result.returncode and expect_failure in result.stdout, result.stdout
        else:
            assert result.returncode == 0 and "Local bridge verified" in result.stdout, result.stdout

    assert (setup / "INSTALL.md").is_file()
    assert (setup / "AGENT-PROMPT.txt").is_file()
    # A modified payload or an unrelated existing app must stop before any install.
    payload = setup / "Payload/Chrome/check.js"
    original = payload.read_bytes()
    payload.write_bytes(b"changed")
    run("--no-open", expect_failure="packaged extension failed")
    assert not application.exists() and not chrome.exists() and not host.exists()
    payload.write_bytes(original)
    application.parent.mkdir()
    application.write_text("unrelated file")
    run("--no-open", expect_failure="Nothing was replaced")
    assert application.read_text() == "unrelated file" and not host.exists()
    application.unlink()
    print("Tampered extension and target collision rejected", flush=True)

    run("--no-open")
    assert shortcut.is_symlink() and shortcut.resolve() == application
    config = json.loads(host.read_text())
    extension_id = (ROOT / "extension-id.txt").read_text().strip()
    assert config["path"] == str(application / "Contents/Resources/chrome-bridge")
    assert config["allowed_origins"] == [f"chrome-extension://{extension_id}/"]
    before = (application.stat().st_ino, chrome.stat().st_ino, host.stat().st_ino)
    run("--no-open")
    assert before == (application.stat().st_ino, chrome.stat().st_ino, host.stat().st_ino)
    config["allowed_origins"].append("chrome-extension://" + "a"*32 + "/")
    host.write_text(json.dumps(config))
    run("--verify", expect_failure="Check the Chrome registration")
    run("--no-open", expect_failure="Nothing was replaced")
    assert json.loads(host.read_text()) == config
    host.unlink()
    shortcut.unlink()
    shortcut.write_text("other shortcut")
    run("--no-open")
    assert shortcut.read_text() == "other shortcut"
    print("Repeat install, mismatched registration, repair and Desktop protection passed", flush=True)

    # Run from the installed locations alone. Nothing may depend on the setup folder.
    installer = installer.rename(home / "Verify.command")
    setup.rename(work / "Moved download")
    run("--verify")
    assert not (support / "Input Index/Inbox3").exists()
    if options.chrome:
        subprocess.run(["node", "test/agent-chrome.js", home], cwd=ROOT, check=True)
    if options.media:
        subprocess.run(["/bin/bash", "test/packaged.sh", application / "Contents/Resources"],
                       env=env, cwd=ROOT, check=True)
    assert library.read_text() == "preserve this test library"
    print("Mac app, offline bridge, permanent paths and library preservation passed", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--chrome", action="store_true", help="Use playwright-core and Chrome for Testing")
    parser.add_argument("--media", action="store_true", help="Include the loopback and media tests")
    with tempfile.TemporaryDirectory(prefix="kit-smoke.", dir=ROOT / ".build") as folder:
        exercise(Path(folder), parser.parse_args())
