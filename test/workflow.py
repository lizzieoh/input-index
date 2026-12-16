"""Local fixtures only. Exercise media resolution, Finder import and the Figma protocol."""
import base64,io,json,os,runpy,sys,subprocess,tempfile,uuid
from pathlib import Path
from unittest.mock import patch
from email.message import Message
from PIL import Image
r=Path(sys.argv[1] if len(sys.argv)>1 else 'Resources').resolve()
script=r/'original.py'
module=runpy.run_path(str(script))
with tempfile.TemporaryDirectory() as td:
    folder=Path(td)
    class Response(io.BytesIO):
        def __init__(self,link,payload,mime):
            self.url=link
            self.headers=Message()
            self.headers['Content-Type']=mime
            self.headers['Content-Length']=str(len(payload))
            super().__init__(payload)
    def fetch(req,**kwargs):
        link=req.full_url
        if link.endswith('detail'):
            return Response(link,b'<meta property="og:image" content="wrong.png"><img src="medium.png">','text/html')
        colors={'thumb.png':(96,'red'),'wrong.png':(1600,'blue'),'medium.png':(240,'red'),'large.png':(800,'red')}
        size,color=colors[link.split('/')[-1]]
        buf=io.BytesIO()
        Image.new('RGB',(size,size),color=color).save(buf,format='PNG')
        return Response(link,buf.getvalue(),'image/png')
    with patch('urllib.request.urlopen',fetch):
        resolve=module['resolve']
        url='https://example.org/'
        got=resolve(url+'thumb.png','',{'detail':url+'detail','variants':[url+'large.png']},folder,{})
        assert got[0]==url+'large.png'
        assert Image.open(folder/'asset').size==(800,800)
        try:resolve(url+'thumb.png','',{'variants':[url+'wrong.png']},folder,{})
        except ValueError as e:assert 'Preview only' in str(e)
        else:raise AssertionError('unrelated image accepted')
    assert '/originals/' in module['upgrade']('https://i.pinimg.com/236x/foo/bar.jpg')
    img=folder/'chair.png'
    img.write_bytes((folder/'asset').read_bytes())
    fixture=folder/'library';fixture.mkdir()
    env=dict(os.environ,HOME=td,INPUT_INDEX_FOLDER='')
    cmd=[sys.executable,'-I','-B',str(r/'save.py'),str(img),'','{}']
    assert subprocess.run(cmd,cwd=fixture,env=env,capture_output=True).returncode!=0
    row=json.loads(subprocess.check_output(cmd+['--local'],cwd=fixture,env=env))
    assert row['managed'] and row['url']==img.as_uri() and (fixture/row['name']).read_bytes()==img.read_bytes()
    assert img.exists()
    print('Largest matching image, unrelated preview rejection and Finder copy passed')
    handler=(r/'figma.py').read_text()
    handler=handler[:handler.index('key=sys.stdin')]+handler[handler.index('class Handler'):handler.index('HTTPServer((')]
    context={'__file__':str(r/'figma.py')}
    exec(handler,context)
    context.update(root=fixture,key='test-queue')
    class Mock(context['Handler']):
        def __init__(self):self.headers={'X-Clippings':'test-queue'}
        def send(self,obj,status=200):return (status,obj)
        def request(self,path):
            self.path=path
            status,obj=self.do_POST()
            assert status==200,(status,obj)
            return obj
    handler=Mock()
    queue=folder/'jobs';queue.mkdir()
    os.chdir(queue)
    item=row['id']
    job=item+'-'+str(uuid.uuid4()).upper()
    path=Path(job+'.clip')
    row['instance']='A'
    (fixture/'.library.json').write_text(json.dumps([row]))
    path.write_text('old')
    assert not handler.request('/next') and not path.exists()
    path.write_text('A')
    entry=handler.request('/next')
    assert entry['id']==item and entry['job']==job and base64.b64decode(entry['bytes'])==img.read_bytes()
    handler.request('/pause/'+job)
    assert handler.request('/next')['paused']==1
    handler.request('/retry')
    handler.request('/ack/'+item)
    assert path.exists()
    handler.request('/ack/'+job)
    assert not path.exists()
    path.write_text('A')
    missing=fixture/row['name'];missing.rename(fixture/'shelved.png')
    assert handler.request('/next')['skipped'] and path.with_suffix('.paused').exists()
    print('Figma transfer identity, stale ACK, pause, skip and retry passed')
