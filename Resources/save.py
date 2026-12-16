import os, sys, subprocess as sp, tempfile, pathlib, hashlib, shutil, json, urllib.request, re
from urllib.parse import urlsplit,unquote
Path=pathlib.Path
root=Path.cwd()
tools=Path(__file__).resolve().parent/'Runtime/bin'
if tools.is_dir(): os.environ['PATH']=str(tools)+':/usr/bin:/bin'
os.environ.pop('PYTHONPATH',None)
os.environ['PYTHONDONTWRITEBYTECODE']='1'
def run(args):
    p=sp.run(args,capture_output=True,text=True,timeout=1800)
    if p.returncode: raise ValueError(p.stderr.strip().splitlines()[-1][:280] if p.stderr else 'Download failed')
    return p.stdout
import runpy
resolve=runpy.run_path(str(Path(__file__).resolve().with_name('original.py')))['resolve']
def save(url,ref,metadata="{}",mode=""):
    local=mode=="--local"
    if not local and urlsplit(url).scheme not in ('http','https'): raise ValueError('Use an http or https link')
    with tempfile.TemporaryDirectory(dir=root) as d:
        tmp=Path(d)
        headers={'User-Agent':'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 Version/18.0 Safari/605.1.15'}
        if ref: headers['Referer']=ref
        if local:
            source=Path(url)
            if not source.is_absolute() or not source.is_file():raise ValueError("Source file unavailable")
            shutil.copyfile(source,tmp/'asset')
            url=source.as_uri()
            ref=""
        else:
            url,ref=resolve(url,ref,json.loads(metadata),tmp,headers)
        if ref: headers['Referer']=ref
        ext=Path(urlsplit(url).path).suffix.lower()[1:]
        file=tmp/'asset'
        if not file.exists():
            file=None
            try:
                with urllib.request.urlopen(urllib.request.Request(url,headers=headers),timeout=30) as r:
                    mime=r.headers.get_content_type()
                    ext=Path(unquote(urlsplit(r.url).path)).suffix.lower()[1:]
                    if (mime.startswith(('image/','video/')) or mime=='application/octet-stream') and 'mpegurl' not in mime and ext not in ('m3u8','mpd'):
                        file=tmp/'asset'
                        with file.open('wb') as out: shutil.copyfileobj(r,out)
                        if r.headers.get('Content-Length') and file.stat().st_size!=int(r.headers['Content-Length']): raise ValueError('Incomplete transfer')
            except OSError:
                file=None
        title=Path(unquote(urlsplit(url).path)).stem
        if not file:
            args=[sys.executable,'-I','-m','yt_dlp','--ignore-config','--js-runtimes','node:'+(shutil.which('node') or 'node'),'--abort-on-unavailable-fragments','--no-simulate','--print','after_move:filepath','-S','res,vcodec:h264','--merge-output-format','mp4','-f','bv[ext=mp4]+ba[ext=m4a]/b[ext=mp4]/bv+ba/b','--no-playlist','--playlist-items','1','--socket-timeout','20','--retries','2','--no-progress','--no-cache-dir','--restrict-filenames','-P',d,'-o','%(title).100s.%(ext)s',*(['--referer',ref] if ref else []),'--',url]
            file=Path(run(args).strip().splitlines()[-1])
            if file.resolve().parent!=tmp.resolve() or not file.is_file(): raise ValueError('No complete video downloaded')
            title=file.stem
            ext=file.suffix[1:]
        info=json.loads(run(['ffprobe','-v','error','-protocol_whitelist','file','-format_whitelist','mov,matroska,webm,avi,flv,mpegts,mpeg,asf,gif,apng,image2,jpeg_pipe,png_pipe,webp_pipe,avif,heif,bmp_pipe,tiff_pipe,ico,ogg,mjpeg,webp','-show_streams','-show_format','-of','json',str(file)]))
        v=next((s for s in info['streams'] if s['codec_type']=='video'),None)
        if not v: raise ValueError('No playable media')
        fmt=info['format']['format_name'].split(',')[0]
        still=fmt.endswith('_pipe') or fmt in ('gif','apng','image2','webp','ico') or (v['codec_name'] in ('av1','hevc') and v.get('nb_frames')=='1')
        ext={'jpeg_pipe':'jpg','apng':'png','mov':('avif' if v['codec_name']=='av1' else 'heic') if still else ('mov' if ext=='mov' else 'mp4'),'matroska':'webm' if ext=='webm' else 'mkv','mpegts':'ts','asf':'wmv','image2':'jpg','mjpeg':'jpg'}.get(fmt,fmt.replace('_pipe',''))
        with file.open('rb') as f: digest=hashlib.file_digest(f,'sha256').hexdigest()
        name=(re.sub(r'[^\w -]',' ',title).strip()[:65] or 'Clip')+'-'+digest[:16]+'.'+ext
        thumb=tmp/'preview.jpg'
        run(['ffmpeg','-nostdin','-v','error','-protocol_whitelist','file','-i',str(file),'-frames:v','1','-vf','scale=480:480:force_original_aspect_ratio=decrease','-y',str(thumb)])
        (root/'.thumbs').mkdir(exist_ok=True)
        thumb.replace(root/'.thumbs'/(digest+'.jpg'))
        if not still or ext=='gif':
            sampler=runpy.run_path(str(Path(__file__).resolve().with_name('motion.py')))
            sampler['sample'](file,root/'.thumbs',digest)
        folder=os.environ.get('INPUT_INDEX_FOLDER') or None
        target=Path(folder) if folder else root
        if not target.is_absolute() or not target.is_dir():
            raise ValueError('Save folder unavailable. Reconnect it or choose another folder.')
        index=root/'.library.json'
        if index.exists():
            previous=next((c for c in json.loads(index.read_text()) if c['id']==digest),None)
            if previous:
                old=Path(previous.get('saveFolder') or root)/previous['name']
                if not old.is_file() and not previous.get('saveFolder') and (root/'.dropbox-enabled').exists():
                    old=Path.home()/'Library/CloudStorage/Dropbox'/root.name/previous['name']
                if not old.is_file():
                    raise ValueError('Original unavailable. Reconnect its folder or remove the missing library entry before saving again.')
                print(json.dumps(previous))
                return
        output=target/name
        created=not output.exists()
        if output.is_symlink(): raise ValueError('Invalid destination')
        if output.exists():
            with output.open('rb') as f:
                if hashlib.file_digest(f,'sha256').hexdigest()!=digest: raise ValueError('File name conflict')
        elif folder:
            # Publish only a complete file, never replace an existing destination.
            import ctypes
            with tempfile.NamedTemporaryFile(dir=target,prefix='.input-index-',delete=False) as dest:
                stage=Path(dest.name)
            try:
                with stage.open('wb') as dest, file.open('rb') as src:
                    shutil.copyfileobj(src,dest)
                    dest.flush()
                    os.fsync(dest.fileno())
                rename=ctypes.CDLL(None,use_errno=True).renamex_np
                if rename(os.fsencode(stage),os.fsencode(output),4): # RENAME_EXCL
                    code=ctypes.get_errno()
                    raise OSError(code,os.strerror(code))
            finally:
                stage.unlink(missing_ok=True)
        else:
            os.link(file,output)
        print(json.dumps(dict(saveFolder=folder,managed=created,id=digest,name=name,source=ref or url,url=url,video=not still,size=str(v['width'])+' × '+str(v['height']),tags='',star=False)))
try: save(*sys.argv[1:])
except Exception as e: print(str(e) or 'No media found');sys.exit(1)
