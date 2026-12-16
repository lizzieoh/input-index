import sys,sqlite3,json,os,stat,runpy
from pathlib import Path
from functools import lru_cache
import numpy as np
import onnxruntime as ort

ort.disable_telemetry_events()
base=Path(__file__).resolve().parent
here=base/'Models'
library='Clippings' if (base/'legacy-library').exists() else 'Input Index'
root=Path.home()/'Pictures'/library
cache=Path.home()/'Library/Caches'/library
cache.mkdir(parents=True,exist_ok=True)
db=sqlite3.connect(cache/'clip-b32-v1.sqlite',timeout=15)
db.execute('CREATE TABLE IF NOT EXISTS vectors(id TEXT PRIMARY KEY, vec BLOB)')
db.execute('CREATE TABLE IF NOT EXISTS frames(id TEXT, frame INT, vec BLOB, PRIMARY KEY(id,frame))')
@lru_cache(maxsize=2)
def model(kind):
    opts=ort.SessionOptions()
    opts.intra_op_num_threads=3
    return ort.InferenceSession(str(here/(kind+'_model_quantized.onnx')),opts,providers=['CPUExecutionProvider'])
def unit(v):
    return v/np.maximum(np.linalg.norm(v,axis=-1,keepdims=True),1e-8)
def catalog():
    data=json.loads((root/'.library.json').read_text())
    ids=[c['id'] for c in data]
    if len(ids)!=len(set(ids)) or any(not isinstance(i,str) or not i.isalnum() for i in ids):
        raise ValueError('Invalid library')
    return data
def index():
    from PIL import Image,ImageOps
    rows=catalog()
    active={c['id'] for c in rows}
    known={row[0] for row in db.execute('SELECT id FROM vectors')}
    samples=set(db.execute('SELECT id,frame FROM frames'))
    with db:
        db.executemany('DELETE FROM vectors WHERE id=?',[(i,) for i in known-active])
        db.executemany('DELETE FROM frames WHERE id=?',[(i,) for i in {k for k,n in samples}-active])
    thumbs=root/'.thumbs'
    todo=[]
    for c in rows:
        key=c['id']
        if key not in known:todo.append((key,0,thumbs/(key+'.jpg')))
        if not c.get('video') and not c.get('name','').lower().endswith('.gif'):continue
        first=thumbs/(key+'.1.jpg')
        if not first.exists() and (base/'motion.py').exists():
            # Never download online-only originals for a background index pass.
            path=Path(c.get('saveFolder') or root)/c['name']
            try:
                info=path.lstat()
                if path.name==c['name'] and stat.S_ISREG(info.st_mode) and not getattr(info,'st_flags',0)&0x40000000:
                    runpy.run_path(str(base/'motion.py'))['sample'](path,thumbs,key)
            except OSError:pass
        for n in range(1,6):
            path=thumbs/(key+'.'+str(n)+'.jpg')
            if (key,n) not in samples and path.is_file():todo.append((key,n,path))
    if not todo:return
    net=model('vision')
    for offset in range(0,len(todo),8):
        batch=[];keys=[]
        for i,n,source in todo[offset:offset+8]:
            try:
                with Image.open(source) as im:
                    rgb=ImageOps.fit(im.convert('RGB'),(224,224),method=Image.Resampling.BICUBIC)
                    batch.append(np.asarray(rgb,dtype=np.float32))
                    keys.append((i,n))
            except OSError:continue
        if not keys:continue
        x=(np.stack(batch)/255-[.48145466,.4578275,.40821073])/[.26862954,.26130258,.27577711]
        vectors=unit(net.run(None,{'pixel_values':x.transpose(0,3,1,2).astype('float32')})[0])
        with db:
            for (k,n),v in zip(keys,vectors):
                if n:db.execute('INSERT OR REPLACE INTO frames VALUES (?,?,?)',(k,n,v.tobytes()))
                else:db.execute('INSERT OR REPLACE INTO vectors VALUES (?,?)',(k,v.tobytes()))

@lru_cache(maxsize=1)
def tokens():
    from tokenizers import Tokenizer
    tokenizer=Tokenizer.from_file(str(here/'tokenizer.json'))
    tokenizer.enable_truncation(max_length=77)
    return tokenizer
@lru_cache(maxsize=200)
def encode(prompt):
    ids=np.array([tokens().encode(prompt).ids],dtype=np.int64)
    return model('text').run(None,{'input_ids':ids})[0][0]
def search(q,expansion="",eligible=None,with_frames=False):
    if q.lower().strip() in ('face','faces'):q='a close up portrait of a human face'
    prompts=[q,'a photo of '+q]
    if 'moody' in q.split():prompts.append(q+' dramatic lighting, deep shadows, contemplative mood')
    if expansion:prompts.append(q+', '+expansion)
    query=unit(unit(np.stack([encode(p) for p in prompts])).mean(axis=0))
    allowed=set(eligible) if eligible is not None else {c['id'] for c in catalog()}
    rows=[r for r in db.execute('SELECT id,0,vec FROM vectors UNION ALL SELECT id,frame,vec FROM frames') if r[0] in allowed]
    best={}
    if rows:
        scores=np.stack([np.frombuffer(v,dtype='float32') for _,_,v in rows])@query
        for (i,n,_),score in zip(rows,scores):
            if i not in best or score>best[i][0]:best[i]=(float(score),n)
    ordered=sorted(best,key=lambda i:-best[i][0])
    hits={}
    if ordered:
        vals=np.array([best[i][0] for i in ordered])
        cutoff=max(.22,float(vals.max())-.06)
        if len(ordered)>30:cutoff=max(cutoff,min(float(vals.max()),float(vals.mean()+1.6*vals.std())))
        hits={i:best[i][0] for i in ordered if best[i][0]>=cutoff}
    if with_frames:return {'scores':hits,'moments':{i:best[i][1] for i in hits if best[i][1]}}
    return hits
if __name__=='__main__':
    if sys.argv[1]=='index':index()
    elif sys.argv[1]=='serve':
        for line in sys.stdin:
            try:
                data=json.loads(line)
                result=search(data['query'],data['scene'],data['eligible'],True)
            except Exception:result={'error':'Search unavailable'}
            print(json.dumps(result,allow_nan=False),flush=True)
    else:print(json.dumps(search(*sys.argv[2:])))
