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
    legacy=pathlib.Path(__file__).with_name("legacy-library").exists()
    folder=pathlib.Path.home()/'Library/Application Support'/('Clippings' if legacy else 'Input Index')/'Inbox3'
    if req.get('action')=='status':
        job=str(uuid.UUID(req['job']))
        path=folder/(job+'.receipt')
        reply({'ok':True,**(json.loads(path.read_text()) if path.is_file() else {})})
        sys.exit(0)
    items=req.get('items')
    if not isinstance(items,list) or not items:raise ValueError("No media selected")
    if not all(isinstance(i,dict) and isinstance(i.get('preview'),str) for i in items):raise ValueError("Invalid item")
    req={'items':items,'page':req.get('page','')}
    folder.mkdir(parents=True,exist_ok=True)
    path=folder/str(uuid.uuid4())
    path.write_text(json.dumps(req))
    path.rename(path.with_suffix('.json'))
    subprocess.run(['/usr/bin/open','-g',str(pathlib.Path(__file__).resolve().parents[2])],check=True)
    reply({'ok':True,'job':path.name})
except Exception as e:reply({'error':str(e)})
