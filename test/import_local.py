"""Exercise the isolated interpreter used by the packaged Mac app."""
import http.server, json, os, pathlib, subprocess, sys, tempfile, threading
from pathlib import Path
image = Path("Chrome/icon128.png").read_bytes()
script = Path(sys.argv[1] if len(sys.argv)>1 else "Resources/save.py").resolve()
class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Type", "image/png")
        self.send_header("Content-Length", str(len(image)))
        self.end_headers()
        self.wfile.write(image)

with tempfile.TemporaryDirectory() as root, http.server.HTTPServer(("127.0.0.1", 0), Handler) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    url = f"http://127.0.0.1:{server.server_port}/image.png"
    dest = Path(root)/"chosen folder"
    dest.mkdir()
    output = subprocess.check_output([sys.executable, "-I", "-B", str(script), url, "", "{}"],
        cwd=root, env=dict(os.environ, INPUT_INDEX_FOLDER=str(dest)))
    entry = json.loads(output)
    assert entry["size"] == "128 × 128" and entry["source"] == url
    assert (dest/entry["name"]).read_bytes() == image
    server.shutdown()
    print("Isolated import passed")
