import base64,json,re,urllib.request,subprocess
from html.parser import HTMLParser
from urllib.parse import urlsplit,urljoin
from pathlib import Path

class Detail(HTMLParser):
    def __init__(self):
        super().__init__()
        self.media=[]
        self.images=[]
    def handle_starttag(self,tag,attrs):
        a=dict(attrs)
        if tag=='meta' and (a.get('property') or a.get('name')) in ('og:image','og:image:secure_url','twitter:image'):
            self.media.append(a.get('content'))
        if tag=='link' and a.get('rel')=='image_src':self.media.append(a.get('href'))
        if tag=='img':
            if re.search('avatar|logo|icon|sprite',str(a),re.I):return
            self.images.append(a.get('src'))
            for k in ('data-original','data-full','data-zoom-image'):self.media.append(a.get(k))
            if a.get('srcset'):
                choices=[i.split() for i in a['srcset'].split(',') if i.strip()]
                if choices:self.media.append(max(choices,key=lambda x:int(re.sub('[^0-9]','',x[-1])[:6] or 0) if len(x)>1 else 0)[0])
        if tag=='a' and ('download' in a or re.search(r'original|full.size',str(a.get('title')),re.I)):self.media.append(a.get('href'))

def upgrade(url):
    u=urlsplit(url)
    if u.hostname=='images.are.na':
        try:
            obj=json.loads(base64.urlsafe_b64decode(u.path[1:]+'==='))
            if obj.get('bucket')=='arena_images' and re.fullmatch(r'\d+/original_[\w.-]+',obj['key']):
                raw=json.dumps(dict(bucket='arena_images',key=obj['key'],edits={}),separators=(',',':')).encode()
                return 'https://images.are.na/'+base64.urlsafe_b64encode(raw).decode()
        except Exception:pass
    if re.fullmatch(r'i[0-9]*\.pinimg\.com',u.hostname or ''):
        path=re.sub(r'^/(?:\d+x\d*|x\d+)(?:_[\w-]+)?/','/originals/',u.path)
        return u._replace(path=path).geturl()
    return url

def resolve(preview,ref,item,tmp,headers):
    detail=item.get('detail','')
    options=item.get('variants',[])[:8]
    direct=upgrade(preview)
    if direct!=preview:
        options=[direct]+options
    elif detail and urlsplit(detail).scheme in ('http','https'):
        try:
            with urllib.request.urlopen(urllib.request.Request(detail,headers=headers),timeout=12) as r:
                if r.headers.get_content_type().startswith('video/'):
                    return detail,ref
                if r.headers.get_content_type().startswith('image/'):
                    options.insert(0,detail)
                if r.headers.get_content_type()=='text/html':
                    p=Detail()
                    p.feed(r.read(4000000).decode('utf8','replace'))
                    choices=p.media+([p.images[0]] if len(p.images)==1 else [])
                    options.extend(urljoin(r.url,x) for x in choices if x)
        except Exception:pass
    if item.get('pinOnly'):
        options=[x for x in options if urlsplit(x).hostname=='i.pinimg.com'][:1]
    if not options:
        if detail:raise ValueError('No full-size file found. Open the image detail view and scan again.')
        return preview,ref
    best=None
    candidates=[]
    for x in options:
        original=upgrade(x)
        candidates.append(original)
        u=urlsplit(original)
        if u.hostname=='i.pinimg.com' and u.path.startswith('/originals/'):
            for suffix in ['.jpg','.png','.gif','.webp']:
                candidates.append(u._replace(path=str(Path(u.path).with_suffix(suffix))).geturl())
        elif x!=original:
            candidates.append(x)
    if not item.get('pinOnly'):candidates.append(preview)
    for i,s in enumerate(dict.fromkeys(candidates)):
        if i>12 or urlsplit(s).scheme not in ('http','https'):continue
        origin=detail if detail and s!=preview else ref
        try:
            path=tmp/('choice'+str(i))
            h=dict(headers)
            if origin:h['Referer']=origin
            with urllib.request.urlopen(urllib.request.Request(s,headers=h),timeout=20) as r:
                if not r.headers.get_content_type().startswith('image/'):continue
                with path.open('wb') as f:
                    while chunk:=r.read(1024*256):f.write(chunk)
                if r.headers.get('Content-Length') and path.stat().st_size!=int(r.headers['Content-Length']):continue
            probe=subprocess.check_output(['ffprobe','-v','quiet','-protocol_whitelist','file','-format_whitelist','jpeg_pipe,png_pipe,webp_pipe,gif,apng,mov,bmp_pipe,tiff_pipe','-select_streams','v:0','-show_entries','stream=width,height','-of','csv=p=0',str(path)],timeout=15)
            w,h=map(int,probe.splitlines()[0].split(b',')[:2])
            if not best or w*h>best[0]:best=(w*h,s,origin,path)
            if s==direct and direct!=preview:break
            if urlsplit(s).hostname=='i.pinimg.com' and urlsplit(s).path.startswith('/originals/'):break
        except Exception:continue
    if not best or (best[1]==preview and (direct!=preview or detail) and not any(x==preview for x in options)):
        raise ValueError('Only the preview was available. Open the original and try again.')
    best[3].replace(tmp/'asset')
    return best[1],best[2]
