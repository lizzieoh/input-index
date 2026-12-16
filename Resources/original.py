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

def fetch_image(link,origin,tmp,headers,number):
    from PIL import Image,ImageOps
    path=tmp/('choice'+str(number))
    request=urllib.request.Request(link,headers={**headers,**({'Referer':origin} if origin else {})})
    with urllib.request.urlopen(request,timeout=20) as response:
        if not response.headers.get_content_type().startswith('image/'):raise ValueError('Not an image')
        with path.open('wb') as out:
            while chunk:=response.read(256*1024):out.write(chunk)
        length=response.headers.get('Content-Length')
        if length and path.stat().st_size!=int(length):raise ValueError('Incomplete transfer')
    with Image.open(path) as raw:
        width,height=raw.size
        raw.draft('RGB',(128,128))
        raw.thumbnail((128,128))
        sample=ImageOps.exif_transpose(raw).convert('RGB')
    return width*height,sample,path

def same_picture(a,b):
    from PIL import ImageChops,ImageOps,ImageStat
    def difference(x,y):
        diff=ImageChops.difference(x.resize((28,28)),y.resize((28,28)))
        return sum(ImageStat.Stat(diff).mean)/3
    ratio=(a.width/a.height)/(b.width/b.height)
    if .92<=ratio<=1.08:return difference(a,b)<22
    return difference(a,ImageOps.fit(b,a.size))<16

def resolve(preview,ref,item,tmp,headers):
    detail=item.get('detail','')
    variants=[s for s in item.get('variants',[]) if s and s!=preview][:10]
    direct=upgrade(preview)
    page=[]
    if direct==preview and detail and urlsplit(detail).scheme in ('http','https'):
        try:
            with urllib.request.urlopen(urllib.request.Request(detail,headers=headers),timeout=12) as r:
                mime=r.headers.get_content_type()
                if mime.startswith('video/'):return detail,ref
                if mime.startswith('image/'):page.append(detail)
                if mime=='text/html':
                    parser=Detail()
                    parser.feed(r.read(4000000).decode('utf8','replace'))
                    page.extend(urljoin(r.url,x) for x in parser.media+parser.images if x)
        except (OSError,ValueError):pass
    if item.get('pinOnly'):
        page=[s for s in page if urlsplit(s).hostname=='i.pinimg.com'][:1]
        variants=[]
    if not (variants or page or detail or direct!=preview):return preview,ref

    # Only an asset-specific CDN rewrite may skip visual comparison. Page-wide
    # metadata and unrelated srcsets are suggestions, never proof of identity.
    pinned=item.get('pinOnly')
    candidates={}
    for link in ([direct] if direct!=preview else [])+variants+page:
        if not isinstance(link,str) or urlsplit(link).scheme not in ('http','https'):continue
        full=upgrade(link)
        exact=full==direct and direct!=preview
        candidates.setdefault(full,exact or pinned)
        u=urlsplit(full)
        if u.hostname=='i.pinimg.com' and u.path.startswith('/originals/'):
            for suffix in ['.jpg','.png','.gif','.webp']:
                candidates.setdefault(u._replace(path=str(Path(u.path).with_suffix(suffix))).geturl(),exact or pinned)
        if full!=link:candidates.setdefault(link,False)
    reference=None
    best=None
    for i,(link,exact) in enumerate(candidates.items()):
        if i>=16:break
        if link==preview:continue
        try:
            if not exact and reference is None:
                reference=fetch_image(preview,ref,tmp,headers,'preview')
            origin=detail or ref
            area,sample,path=fetch_image(link,origin,tmp,headers,i)
            if not exact and (area<reference[0] or not same_picture(reference[1],sample)):continue
            if best is None or area>best[0]:best=(area,link,origin,path)
            if exact:break
        except (OSError,ValueError,SyntaxError):continue
    if best is None:
        # The displayed URL can itself be the documented original on a detail page.
        if direct==preview and preview in page and not variants and not pinned:
            return preview,detail
        raise ValueError("Preview only. Open the full image or retry when the matching original is available.")
    best[3].replace(tmp/'asset')
    return best[1],best[2]
