function collect(target) {
 const items=new Map(), known=new Set()
 function url(s){
  if(!s)return ''
  try{let u=new URL(s,document.baseURI);return /^https?:$/.test(u.protocol)?u.href:''}catch{return ''}
 }
 function add(src,e,video=false){
  const preview=url(src)
  if(!preview||items.has(preview))return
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
  const max=Math.max(e?.naturalWidth||0,e?.naturalHeight||0)
  let skip=''
  if(!video){
   if(/(?:^|[^a-z0-9])(logos?|wordmark|logotype|favicons?|apple-touch-icon|avatars?|profile[-_ ]?(pic|photo|image)|icons?|sprites?|emoji|badges?|spacer|tracking|pixel|placeholder|skeleton|loader|spinner|blank|transparent)(?:[^a-z0-9]|$)/i.test(hints))skip='Logo or interface graphic'
   else if(max && max<=80 && !detail && !variants.length)skip='Tiny image'
   else if(e?.closest('nav,[role="navigation"],[role="toolbar"]')&&!variants.length)skip='Navigation'
   else if(/\.(svg|ico)$/i.test(path)&&!detail)skip='Interface graphic'
   else if(e?.closest('header') && a && new URL(detail||location.href).pathname==='/')skip='Site branding'
  }
  items.set(preview,{preview,detail:video?'':detail,variants,video,skip})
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
  add(e.currentSrc||e.src||e.dataset.src,e,e.tagName!=='IMG')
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
