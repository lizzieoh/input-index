"""Verify motion indexing, removals, a warm search and scoped filters in a new HOME."""
import json,os,subprocess,sys,tempfile,sqlite3,io
from pathlib import Path
r=Path(sys.argv[1]).resolve()
b=r/'Runtime/bin'
py=b/'python3.12'
with tempfile.TemporaryDirectory() as temp:
 home=Path(temp)
 name='Clippings' if (r/'legacy-library').exists() else 'Input Index'
 root=home/'Pictures'/name
 root.mkdir(parents=True)
 db=home/'Library/Caches'/name/'clip-b32-v1.sqlite'
 env=dict(os.environ,HOME=temp,INPUT_INDEX_FOLDER='',PATH=str(b)+':/usr/bin:/bin')
 video=home/'blue.mp4'
 subprocess.run([str(b/'ffmpeg'),'-v','error','-f','lavfi','-i','color=c=blue:s=320x240:d=2','-c:v','libx264','-pix_fmt','yuv420p',str(video)],check=True,env=env)
 png=Path('Chrome/icon128.png').resolve()
 def save(src):
  return json.loads(subprocess.check_output([str(py),'-I','-B',str(r/'save.py'),str(src),'','{}','--local'],env=env,cwd=root,timeout=180))
 v,p=save(video),save(png)
 assert v['video'] and not p['video']
 assert len(list((root/'.thumbs').glob(v['id']+'.*.jpg')))==5
 catalog=root/'.library.json'
 search=[str(py),'-I','-B',str(r/'search.py')]
 def index(clips):
  catalog.write_text(json.dumps(clips))
  subprocess.run(search+['index'],cwd=root,env=env,check=True,timeout=180)
 index([v,p])
 with sqlite3.connect(db) as con:
  assert con.execute('select count(*) from vectors').fetchone()==(2,)
  assert con.execute('select count(*) from frames').fetchone()==(5,)
 requests=[dict(query='solid blue background',scene='',eligible=ids) for ids in [[v['id']],[],[p['id']]]]
 raw=subprocess.check_output(search+['serve'],env=env,cwd=root,input=''.join(json.dumps(q)+'\n' for q in requests).encode(),timeout=180)
 answers=[json.loads(line) for line in raw.splitlines()]
 assert len(answers)==3
 for req,answer in zip(requests,answers):
  assert set(answer['scores']).issubset(req['eligible']) and set(answer['moments']).issubset(req['eligible'])
 assert v['id'] in answers[0]['scores'],answers
 index([p])
 with sqlite3.connect(db) as con:
  assert con.execute('select count(*) from vectors').fetchone()==(1,)
  assert con.execute('select count(*) from frames').fetchone()==(0,)
 print('Motion sampling, persistent search, eligible-only ranking and deleted-vector cleanup passed')
