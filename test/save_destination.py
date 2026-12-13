import tempfile,os,sys,io,runpy,contextlib,json,types,shutil
from pathlib import Path
r=Path('Resources').resolve()
source=Path('Chrome/icon128.png').resolve()
def resolve(url,ref,metadata,tmp,headers):
 shutil.copyfile(source,tmp/'asset')
 return url,ref
run_path=runpy.run_path
runpy.run_path=lambda path,*a,**kw: {'resolve':resolve} if Path(path).name=='original.py' else run_path(path,*a,**kw)
compile((r/'figma.py').read_text(),'figma.py','exec')
with tempfile.TemporaryDirectory() as directory:
 os.chdir(directory)
 dest=Path(directory)/'new folder'
 dest.mkdir()
 os.environ['INPUT_INDEX_FOLDER']=str(dest)
 sys.argv=['save.py','https://example.org/test.png','https://example.org/post']
 def save():
  buf=io.StringIO()
  with contextlib.redirect_stdout(buf):
   try: runpy.run_path(str(r/'save.py'))
   except SystemExit: print(buf.getvalue(),file=sys.stderr);raise
  return json.loads(buf.getvalue())
 c=save()
 print(c['size'],c['name'],c['source'])
 assert (dest/c['name']).read_bytes()==source.read_bytes() and not Path(c['name']).exists()
 assert Path('.thumbs',c['id']+'.jpg').exists()
 Path('.library.json').write_text(json.dumps([c]))
 del os.environ['INPUT_INDEX_FOLDER']
 assert save()==c and not Path(c['name']).exists()
 def expectError(message):
  with contextlib.redirect_stderr(io.StringIO()) as err:
   try: save()
   except SystemExit:
    assert message in err.getvalue(),err.getvalue()
    return
  raise AssertionError(message)
 (dest/c['name']).unlink()
 expectError('Original unavailable')
 Path('.library.json').write_text('[]')
 os.environ['INPUT_INDEX_FOLDER']=str(dest)
 (dest/c['name']).write_bytes(b'other')
 expectError('File name conflict')
 assert (dest/c['name']).read_bytes()==b'other'
 os.environ['INPUT_INDEX_FOLDER']=str(dest/'missing')
 expectError('Save folder unavailable')
 del os.environ['INPUT_INDEX_FOLDER']
 assert save()['saveFolder']==None and Path(c['name']).exists()
 print('custom, duplicate, default OK')
