import sys,sqlite3,json
from pathlib import Path
here=Path.home()/'Library/Application Support/Input Index/Models'
import numpy as np
import onnxruntime as ort
ort.disable_telemetry_events()
root=Path.home()/'Pictures/Input Index'
cache=Path.home()/'Library/Caches/Input Index'
cache.mkdir(parents=True,exist_ok=True)
db=sqlite3.connect(cache/'clip-b32-v1.sqlite',timeout=15)
db.execute('CREATE TABLE IF NOT EXISTS vectors(id TEXT PRIMARY KEY, vec BLOB)')
def model(kind):
    opts=ort.SessionOptions()
    opts.intra_op_num_threads=4
    return ort.InferenceSession(str(here/(kind+'_model_quantized.onnx')),opts,providers=['CPUExecutionProvider'])
def unit(v):
    return v/np.maximum(np.linalg.norm(v,axis=-1,keepdims=True),1e-8)
def index():
    from PIL import Image,ImageOps
    ids=[c['id'] for c in json.loads((root/'.library.json').read_text())]
    known={r[0] for r in db.execute('SELECT id FROM vectors')}
    todo=[i for i in ids if i not in known]
    if not todo:return
    net=model('vision')
    for offset in range(0,len(todo),8):
        batch=[];keys=[]
        for i in todo[offset:offset+8]:
            try:
                with Image.open(root/'.thumbs'/(i+'.jpg')) as im:
                    rgb=ImageOps.fit(im.convert('RGB'),(224,224),method=Image.Resampling.BICUBIC)
                    batch.append(np.asarray(rgb,dtype=np.float32))
                    keys.append(i)
            except OSError:continue
        if not keys:continue
        x=(np.stack(batch)/255-[.48145466,.4578275,.40821073])/[.26862954,.26130258,.27577711]
        vectors=unit(net.run(None,{'pixel_values':x.transpose(0,3,1,2).astype('float32')})[0])
        with db:db.executemany('INSERT OR REPLACE INTO vectors VALUES (?,?)',[(k,v.tobytes()) for k,v in zip(keys,vectors)])
def search(q,expansion=""):
    from tokenizers import Tokenizer
    tokenizer=Tokenizer.from_file(str(here/'tokenizer.json'))
    tokenizer.enable_truncation(max_length=77)
    net=model('text')
    if q.lower().strip() in ('face','faces'):
        q='a close up portrait of a human face'
    prompts=[q,'a photo of '+q]
    if 'moody' in q.split():prompts.append(q+' dramatic lighting, deep shadows, contemplative mood')
    if expansion:prompts.append(q+', '+expansion)
    vectors=[net.run(None,{'input_ids':np.array([tokenizer.encode(t).ids],dtype=np.int64)})[0][0] for t in prompts]
    query=unit(unit(np.stack(vectors)).mean(axis=0))
    rows=list(db.execute('SELECT id,vec FROM vectors'))
    if not rows:return {}
    scores=np.stack([np.frombuffer(v,dtype='float32') for _,v in rows])@query
    cutoff=max(.22,float(scores.mean()+1.6*scores.std()),float(scores.max())-.06)
    return {rows[i][0]:float(scores[i]) for i in np.argsort(-scores) if scores[i]>=cutoff}
if __name__=='__main__':
    if sys.argv[1]=='index':index()
    else:print(json.dumps(search(*sys.argv[2:])))
