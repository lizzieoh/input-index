import json,re,subprocess,time
from urllib.parse import urlsplit
def scan(req):
    u=urlsplit(req['page'])
    match=re.fullmatch(r'/[\w.-]+/([\w.-]+)(?:/table)?/?',u.path,re.ASCII)
    if u.scheme!='https' or u.hostname not in ('are.na','www.are.na') or not match or match[1] in ('.','..'):raise ValueError('Open an Are.na channel')
    page=int(req['number'])
    if not 1<=page<=10000:raise ValueError('Invalid page')
    url=f'https://api.are.na/v3/channels/{match[1]}/contents?per=100&page={page}'
    response=subprocess.run(['/usr/bin/curl','-q','-fsS','--max-time','20','--retry','1','--retry-delay','2',url],capture_output=True)
    if response.returncode:raise ValueError('Channel unavailable or rate limited')
    payload=json.loads(response.stdout)
    meta=payload['meta']
    items=[]
    for block in payload['data']:
        kind=block.get('type')
        if kind=='Channel':continue
        img=block.get('image') or {}
        preview=(img.get('small') or {}).get('src') or (img.get('medium') or {}).get('src') or img.get('src')
        full=img.get('src')
        att=block.get('attachment') or {}
        target=None
        if kind=='Embed':
            target=(block.get('source') or {}).get('url')
        elif kind=='Attachment' and str(att.get('content_type','')).startswith('video/'):
            target=att.get('url') or att.get('src')
        if target and not target.startswith(('https://','http://')):target=None
        if not preview and not target:continue
        detail='https://www.are.na/block/'+str(block['id'])
        items.append(dict(preview=preview or target,detail=detail,variants=[full] if full and full!=preview else [],target=target,video=bool(target),skip='' if kind=='Image' or target else 'Page preview'))
    return dict(ok=True,items=items,total=meta['total_count'],pages=meta['total_pages'],next=meta['next_page'],entries=len(payload['data']))
