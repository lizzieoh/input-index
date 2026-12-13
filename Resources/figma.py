import os,sys,json,base64,time,threading,subprocess,secrets
from pathlib import Path
from http.server import BaseHTTPRequestHandler,HTTPServer
root=Path.home()/'Pictures/Input Index'
key=sys.stdin.readline().strip()
assert len(key)>=16
parent=os.getppid()
def watch():
    while os.getppid()==parent:time.sleep(2)
    os._exit(0)
threading.Thread(target=watch,daemon=True).start()
class Handler(BaseHTTPRequestHandler):
    def log_message(self,*a):pass
    def send(self,obj,status=200):
        data=json.dumps(obj).encode()
        self.send_response(status)
        self.send_header('Content-Type','application/json')
        self.send_header('Access-Control-Allow-Origin','*')
        self.send_header('Access-Control-Allow-Headers','X-Clippings')
        self.send_header('Access-Control-Allow-Methods','POST, OPTIONS')
        self.send_header('Access-Control-Allow-Private-Network','true')
        self.send_header('Cache-Control','no-store')
        self.send_header('Content-Length',str(len(data)))
        self.end_headers()
        self.wfile.write(data)
    def do_OPTIONS(self):self.send({})
    def do_POST(self):
        if not secrets.compare_digest(self.headers.get('X-Clippings',''),key):return self.send({'error':'Check pairing code'},403)
        try:
            if self.path=='/next':
                files=sorted(Path('.').glob('*.clip'),key=lambda p:p.stat().st_mtime)
                if not files:return self.send({})
                id=files[0].stem
                c=next((x for x in json.loads((root/'.library.json').read_text()) if x['id']==id),None)
                if not c:
                    files[0].unlink()
                    return self.send({})
                base=Path(c.get('saveFolder') or root)
                f=base/c['name']
                if f.resolve().parent!=base.resolve():raise ValueError('Invalid path')
                if base==root and not c.get('saveFolder') and not f.exists() and (root/'.dropbox-enabled').exists():
                    cloud=Path.home()/'Library/CloudStorage/Dropbox/Input Index'
                    f=cloud/c['name']
                    if f.resolve().parent!=cloud.resolve():raise ValueError('Invalid cloud path')
                video=c['video']
                poster=video and (f.stat().st_size>50000000 or f.suffix.lower() not in ['.mov','.mp4','.webm'])
                if poster:f=root/'.thumbs'/(id+'.jpg')
                data=f.read_bytes() if video or (f.suffix in ('.png','.jpg','.gif') and f.stat().st_size<18000000) else subprocess.check_output([str(Path(__file__).parent/'Runtime/bin/ffmpeg'),'-loglevel','error','-i',str(f),'-frames:v','1','-vf','scale=3000:3000:force_original_aspect_ratio=decrease','-f','image2pipe','-vcodec','png','-'])
                enc=lambda b:base64.b64encode(b).decode()
                return self.send(dict(id=id,title=c['name'],tags=c['tags']+' '+', '.join((c.get('analysis') or {}).get('words',[])),video=video and not poster,poster=poster,bytes=enc(data),fallback=enc((root/'.thumbs'/(id+'.jpg')).read_bytes()) if video else ''))
            if self.path.startswith('/ack/'):
                import re
                id=self.path[5:]
                if re.fullmatch('[a-f0-9]{64}',id):
                    Path(id+'.clip').unlink(missing_ok=True)
                    return self.send({})
            self.send({},404)
        except Exception as e:self.send({'error':str(e)},500)
HTTPServer(('127.0.0.1',49382),Handler).serve_forever()
