"""Assemble the self-contained arm64 release from a clean standalone runtime."""
from pathlib import Path
import hashlib, os, sys, shutil, subprocess
from subprocess import check_output, check_call
out=Path(sys.argv[1])
tools=Path('.build/tools/cpython-3.12.16-macos-aarch64-none')
runtime=out/'Runtime'
bin=runtime/'bin'
bin.mkdir(parents=True)
licenses=out/'Notices'
licenses.mkdir()
shutil.copytree(tools/'lib/python3.12',runtime/'lib/python3.12',ignore=shutil.ignore_patterns('__pycache__','*.pyc','pip','pip-*.dist-info','*.a','direct_url.json'))
shutil.copy2(tools/'bin/python3.12',bin)
# This interpreter is statically linked. Omit the build-only embedding library.
for f in (tools/'lib').glob('libtcl*.dylib'):shutil.copy2(f, runtime/'lib')
for f in (runtime/'lib/python3.12').glob('_sysconfigdata*.py'):
    f.write_text(f.read_text().replace(str(tools.resolve()),'/InputIndex/Runtime'))
node=Path(shutil.which('node')).resolve()
shutil.copy2(node,bin/'node')
shutil.copy2(node.parents[1]/'LICENSE',licenses/'Node-LICENSE')
for f in tools.rglob("LICENSE*"):
    if f.is_file() and 'site-packages' not in str(f):
        shutil.copy2(f,licenses/('python-'+'-'.join(f.relative_to(tools).parts)))
done={}
def bundle(source):
    src=source.resolve()
    name=source.name
    if name in done:
        assert done[name]==src
        return
    done[name]=src
    dst=bin/name
    shutil.copy2(src,dst)
    dst.chmod(0o755)
    prefix=src.parent.parent
    if 'Cellar' in src.parts:
        prefix=Path(*src.parts[:src.parts.index('Cellar')+3])
        for f in prefix.iterdir():
            if f.is_file() and f.name.upper().startswith(('COPYING','LICENSE','NOTICE')):
                shutil.copy2(f,licenses/(prefix.parent.name+'-'+f.name))
    args=[]
    if name.endswith('.dylib'):args+=['-id','@loader_path/'+name]
    for line in check_output(['otool','-L',src],text=True).splitlines()[1:]:
        dep=line.strip().split(' (compatibility')[0]
        if dep.startswith(('/usr/lib/','/System/','@')):continue
        path=Path(dep)
        if path.resolve()==src:continue
        bundle(path)
        args+=['-change',dep,'@loader_path/'+path.name]
    if args:check_call(['install_name_tool',*args,dst])
    check_call(['codesign','--force','--sign','-',dst],stderr=subprocess.DEVNULL)
for exe in ['ffmpeg','ffprobe']:bundle(Path(shutil.which(exe)))
for exe in done:
    for row in check_output(['otool','-L',bin/exe],text=True).splitlines()[1:]:
        assert row.strip().startswith(('/System/','/usr/lib/','@loader_path/')),row
(licenses/'Components.txt').write_text('\n'.join(sorted(set(str(p.relative_to('/opt/homebrew/Cellar')).split('/lib/')[0] for p in done.values()))))
models=out/'Models'
models.mkdir()
for line in Path('packaging/models.txt').read_text().splitlines():
    key,digest=line.split()
    file=Path(os.environ.get('MODELS','.build/models'))/Path(key).name
    if not file.exists():
        file.parent.mkdir(parents=True,exist_ok=True)
        check_call(['curl','-fL','--retry','2','-o',file,'https://huggingface.co/Xenova/clip-vit-base-patch32/resolve/6b7c523703ae26e39be4b03774966f8571c7f523/'+key])
    assert hashlib.sha256(file.read_bytes()).hexdigest()==digest
    shutil.copy2(file,models)
