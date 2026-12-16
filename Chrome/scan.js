function collect(target) {
 const items=new Map(), known=new Set()
 function url(s){
  if(!s)return ''
  try{let u=new URL(s,document.baseURI);return /^https?:$/.test(u.protocol)?u.href:''}catch{return ''}
 }
 function source(e){
  const current=url(e.currentSrc)||url(e.src)
  const lazy=['data-src','data-lazy-src','data-original','data-full-src','data-image'].map(k=>url(e.getAttribute?.(k))).find(Boolean)||url(e.dataset?.src)
  const set=e.getAttribute?.('data-srcset')||e.getAttribute?.('srcset')||''
  const alt=lazy||url(set.split(',')[0].trim().split(/\s+/)[0])
  const temporary=!current||/(?:placeholder|spacer|blank|loader|empty|transparent)(?:[._/?-]|$)/i.test(current)
  if(alt&&(temporary||e.dataset?.src||e.naturalWidth<=2))return alt
  return current||alt
 }
 function add(src,e,video=false){
  const preview=url(src)
  if(!preview)return
  const a=e?.closest('a[href]')
  let detail=url(a?.getAttribute('href'))
  if(detail.split('#')[0]===location.href.split('#')[0]||a?.getAttribute('href')?.startsWith('#'))detail=''
  const options=[]
  if(!video){
   for(const el of [e,a]){
    for(const key of ['data-original','data-full','data-full-src','data-zoom-image','data-large','data-hires','data-src'])options.push(url(el?.getAttribute(key)))
   }
   for(const el of [e,...(e?.closest('picture')?.querySelectorAll('source')||[])]){
    for(const k of ['srcset','data-srcset']){
     const set=el?.getAttribute(k)
     if(!set||set.startsWith('data:'))continue
     const candidates=set.split(',').map(s=>s.trim().split(/\s+/)).sort((a,b)=>parseFloat(b[1]||1)-parseFloat(a[1]||1))
     options.push(url(candidates[0][0]))
    }
   }
  }
  const variants=[...new Set(options.filter(x=>x&&x!==preview))]
  for(const x of [preview,detail,...variants])known.add(x)
  const path=new URL(preview).pathname
  const hints=[path,e?.alt,e?.getAttribute('aria-label'),e?.getAttribute('class'),e?.id].join(' ')
  const max=e?.currentSrc&&preview!==url(e.currentSrc)?0:Math.max(e?.naturalWidth||0,e?.naturalHeight||0)
  let skip=''
  if(!video){
   if(/(?:^|[^a-z0-9])(logos?|wordmark|logotype|favicons?|apple-touch-icon|avatars?|profile[-_ ]?(pic|photo|image)|icons?|sprites?|emoji|badges?|spacer|tracking|pixel|placeholder|skeleton|loader|spinner|blank|transparent)(?:[^a-z0-9]|$)/i.test(hints))skip='Logo or interface graphic'
   else if(max && max<=80 && !detail && !variants.length)skip='Tiny image'
   else if(e?.closest('nav,[role="navigation"],[role="toolbar"]')&&!variants.length)skip='Navigation'
   else if(/\.(svg|ico)$/i.test(path)&&!detail)skip='Interface graphic'
   else if(e?.closest('header') && a && new URL(detail||location.href).pathname==='/')skip='Site branding'
  }
  const old=items.get(preview)
  if(old){
   old.variants=[...new Set([...old.variants,...variants])]
   if(!old.detail&&!video)old.detail=detail
   if(!skip)old.skip=''
   return
  }
  items.set(preview,{preview,detail:video?'':detail,variants,video,skip})
 }
 // A transparent link may sit on top of the thumbnail rather than wrapping it.
 if(target?.link){
  const link=url(target.link)
  if(!link)return null
  const directFile=/\.(?:jpe?g|png|gif|avif|webp|mp4|mov|webm)$/i.test(new URL(link).pathname)
  let best=null,score=0
  const anchors=Array.from(document.querySelectorAll('a[href]')).filter(a=>a.href===link)
  for(const a of anchors){
   const rect=a.getBoundingClientRect()
   if(!rect.width||!rect.height)continue
   const candidates=new Set([a,...a.querySelectorAll('img,picture img,[style*="background"]')])
   for(const node of document.elementsFromPoint(rect.left+rect.width/2,rect.top+rect.height/2)){
    if(node.tagName==='IMG'||node.contains(a)||a.contains(node))candidates.add(node)
   }
   for(let el=a.parentElement,n=0;el && n<5 && el!==document.body;el=el.parentElement,n++){
    if(el.querySelectorAll('a[href]').length>10)break
    for(const img of el.querySelectorAll('img,[style*="background"]'))candidates.add(img)
   }
   for(const e of candidates){
    const r=e.getBoundingClientRect()
    const overlap=Math.max(0,Math.min(r.right,rect.right)-Math.max(r.left,rect.left))*Math.max(0,Math.min(r.bottom,rect.bottom)-Math.max(r.top,rect.top))
    if(!overlap || (!a.contains(e) && overlap<0.3*Math.min(rect.width*rect.height,r.width*r.height)))continue
    const src=source(e)||url(getComputedStyle(e).backgroundImage.match(/url\(["']?([^"')]+)/)?.[1])
    if(!src)continue
    add(src,e)
    const candidate=items.get(src)
    const rank=overlap*(a.matches(':focus,:hover')?2:1)*(candidate.skip?0.01:1)
    if(rank>score){best={...candidate,detail:src===link?'':link};score=rank}
   }
  }
  if(best)return best
  if(directFile)return {preview:link,variants:[],detail:''}
  const u=new URL(link)
  if(/(^|\.)pinterest\.com$/.test(u.hostname)&&/^\/pin\/\d+/.test(u.pathname))
   return {preview:link,detail:link,variants:[],pinOnly:true}
  return null
 }
 const page=new URL(location.href)
 const id=/(^|\.)youtube\.com$/.test(page.hostname) &&
  (page.pathname==='/watch'?page.searchParams.get('v'):page.pathname.match(/^\/(?:shorts|embed|live)\/([\w-]+)/)?.[1])
 const primary=id && /^[\w-]{11}$/.test(id) ? 'https://www.youtube.com/watch?v='+id : ''
 if(primary)items.set(primary,{preview:primary,poster:'https://i.ytimg.com/vi/'+id+'/hqdefault.jpg',video:true,detail:'',variants:[],skip:''})
 for(const e of document.querySelectorAll('img,video,video source')){
  if(e.tagName!=='IMG'){
   if(primary)continue
   const src=e.currentSrc||e.src||e.dataset.src
   const link=src?.startsWith('blob:')?url(location.href):url(src)
   if(link){
    add(link,e,true)
    const entry=items.get(link)
    entry.video=true
    entry.poster=url(e.poster||e.parentElement?.poster)
   }
   continue
  }
  const src=source(e)
  add(src,e)
  if(target&&src&&(target===e.currentSrc||target===e.src)&&src!==target&&e.matches?.(':hover'))return items.get(src)
 }
 if(target)return items.get(target)||{preview:target,detail:'',variants:[]}
 for(const e of document.querySelectorAll('*')){
  for(const m of (getComputedStyle(e).backgroundImage||'').matchAll(/url\("([^"]+)"\)/g))if(!known.has(m[1]))add(m[1],e)
  if(typeof e.href==='string'&&!known.has(e.href)&&/\.(jpe?g|png|gif|webp|avif|mp4|mov|webm|m3u8)(\?|$)/i.test(e.href))add(e.href,null,/\.(mp4|mov|webm|m3u8)(\?|$)/i.test(e.href))
 }
 if(!items.size)for(const e of document.querySelectorAll('meta[property="og:image"],meta[property="og:video"]'))add(e.content)
 if(primary)for(const item of items.values())if(item.preview!==primary)item.skip ||= 'Other page media'
 return [...items.values()]
}
