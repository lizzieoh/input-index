import json,sys,struct,subprocess,uuid,pathlib
def reply(d):
    out=json.dumps(d).encode()
    sys.stdout.buffer.write(struct.pack('=I',len(out))+out)
try:
    n=struct.unpack('=I',sys.stdin.buffer.read(4))[0]
    if n>16000000:raise ValueError('Select fewer items')
    req=json.loads(sys.stdin.buffer.read(n))
    if req.get('action')=='channel':
        import runpy
        reply(runpy.run_path(str(pathlib.Path(__file__).with_name('arena.py')))['scan'](req))
        sys.exit(0)
    if not req.get('items'):raise ValueError('No media selected')
    folder=pathlib.Path.home()/'Library/Application Support/Input Index/Inbox3'
    folder.mkdir(parents=True,exist_ok=True)
    path=folder/str(uuid.uuid4())
    path.write_text(json.dumps(req))
    path.rename(path.with_suffix('.json'))
    subprocess.run(['/usr/bin/open','-g',str(pathlib.Path(__file__).resolve().parents[2])],check=True)
    reply({'ok':True})
except Exception as e:reply({'error':str(e)})
