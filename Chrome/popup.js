const $=s=>document.querySelector(s)

// Look for almost empty neutral layouts, without rejecting detailed monochrome photos.
function placeholder(im){
 const canvas=document.createElement('canvas')
 canvas.width=canvas.height=64
 const ctx=canvas.getContext('2d')
 ctx.fillStyle='white'
 ctx.fillRect(0,0,64,64)
 ctx.drawImage(im,0,0,64,64)
 const pixels=ctx.getImageData(0,0,64,64).data
 const counts=new Uint16Array(256)
 let pale=0
 for(let i=0;i<pixels.length;i+=4){
  const r=pixels[i],g=pixels[i+1],b=pixels[i+2]
  if(Math.max(r,g,b)-Math.min(r,g,b)>9)continue
  if(r>=193)pale++
  counts[r]++
 }
 const peaks=Array.from(counts).sort((a,b)=>b-a)
 return peaks[0]>4050 || (pale>3960 && peaks[0]+peaks[1]+peaks[2]>3540)
}
async function scan(){
 const [tab]=await chrome.tabs.query({currentWindow:true,active:true})
 const snapshot=async()=>(await chrome.scripting.executeScript({target:{tabId:tab.id},func:collect}))[0].result
 const items=[],rows=[],known=new Map()
 const channel=/^https:\/\/(www\.)?are\.na\/(?!block\/|search\/)[\w.-]+\/[\w.-]+(?:\/table)?\/?(?:[?#]|$)/i.test(tab.url)
 let progress='',running=false,next=1,entries=0,stop=false
 function append(fresh){
  for(const item of fresh){
   const key=channel&&item.detail?.includes('/block/')?item.detail:item.preview
   if(known.has(key)){
    const i=known.get(key),old=items[i]
    old.variants=[...new Set([...(old.variants||[]),...(item.variants||[])])]
    if(!old.detail)old.detail=item.detail
    if(old.skip&&!item.skip&&old.skip!=='Placeholder'){
     old.skip=''
     if(!rows[i].manual&&mode==='smart')rows[i].box.checked=true
    }
    continue
   }
   known.set(key,items.length)
   items.push(item)
   rows.push(makeRow(item,rows.length))
  }
  update()
 }
 let anchor=-1,paint=null
 let mode='smart',sent=false
 function makeRow(item,i){
  const label=document.createElement('label'),box=document.createElement('input'),im=document.createElement('img')
  box.type='checkbox';box.setAttribute('aria-label',(item.video?'Video ':'Image ')+(i+1))
  box.checked=mode==='all'||(mode==='smart'&&!item.skip)
  im.loading='lazy'
  im.decoding='async'
  im.alt=item.video?'Video':'Media'
  label.title=item.detail||item.preview
  label.append(box,im);$('main').append(label)
  const row={box,manual:false}
  function skip(reason){
   item.skip=reason
   label.className='skipped'
   label.dataset.note=reason
   label.title=reason+' · Click to include\n'+(item.detail||item.preview)
   if(mode==='smart'&&!row.manual)box.checked=false
  }
  if(item.skip)skip(item.skip)
  else if(!item.video){
   im.crossOrigin='anonymous'
   im.onerror=()=>{im.onerror=null;im.removeAttribute('crossorigin');im.src=item.preview}
   im.onload=()=>{
    if(Math.max(im.naturalHeight,im.naturalWidth)<=80&&!item.detail&&!item.variants.length)skip('Tiny image')
    else if(im.hasAttribute('crossorigin')){
     try{if(placeholder(im))skip('Placeholder')}catch{}
    }
    if(!sent&&item.skip)update()
   }
  }
  if(item.video){
   label.dataset.video='true'
   im.alt=''
   im.onerror=()=>im.removeAttribute('src')
   if(item.poster||item.target)im.src=item.poster||item.preview
  }else im.src=item.preview
  box.onchange=()=>{anchor=i;row.manual=true;update()}
  label.onpointerdown=e=>{
   if(e.button!==0)return
   e.preventDefault()
   const range=e.shiftKey&&anchor>=0
   paint=range?rows[anchor].box.checked:!box.checked
   const first=range?anchor:i
   for(let n=Math.min(first,i);n<=Math.max(first,i);n++){
    rows[n].manual=true;rows[n].box.checked=paint
   }
   if(!range)anchor=i
   update()
  }
  label.onclick=e=>{if(e.detail!==0)e.preventDefault()}
  label.onpointerenter=e=>{
   if(!(e.buttons&1)){paint=null;return}
   if(paint!==null){row.manual=true;box.checked=paint;update()}
  }
  return row
 }
 window.onpointerup=window.onblur=()=>{paint=null}
 window.onkeydown=e=>{
  if((e.metaKey||e.ctrlKey)&&e.key.toLowerCase()==='a'){e.preventDefault();$('#all').click()}
 }
 const selected=()=>items.filter((_,i)=>rows[i].box.checked)
 function update(){
  const n=selected().length
  $('#send').disabled=!n||running
  $('#send').textContent=n===1&&selected()[0].video?'Download video':'Save full size · '+n
  const skipped=items.filter((item,i)=>item.skip&&!rows[i].box.checked).length
  $('p').textContent=items.length+' found'+(progress?' · '+progress:'')+(skipped?' · '+skipped+' skipped':'')
 }
 for(const key of ['smart','all','none'])$('#'+key).onclick=()=>{
  anchor=-1;mode=key;sent=false
  rows.forEach((row,i)=>{row.manual=false;row.box.checked=key==='all'||(key==='smart'&&!items[i].skip)})
  update()
 }
 const more=$('#more')
 async function loadChannel(){
  running=true;stop=false;more.textContent='Stop'
  try{
   while(next&&!stop){
    progress='Scanning page '+next;update()
    const data=await chrome.runtime.sendNativeMessage('app.inputindex.chrome',{action:'channel',page:tab.url,number:next})
    if(!data.ok)throw Error(data.error)
    entries+=data.entries
    if(data.next&&data.next<=next)throw Error('Pagination stopped')
    next=data.next
    progress=entries+' / '+data.total+' entries'
    append(data.items)
   }
   if(stop&&next)progress+=' · paused'
   more.hidden=!next
  }catch(e){
   if(!items.length)append(await snapshot())
   progress='Partial scan · '+e.message
  }finally{running=false;more.textContent='Resume';update()}
 }
 async function sweep(){
  running=true;stop=false;more.textContent='Stop'
  const exec=async(func,args=[])=>(await chrome.scripting.executeScript({target:{tabId:tab.id},func,args}))[0].result
  let start
  try{
   start=await exec(()=>[location.href,scrollX,scrollY])
   let bottom=0
   for(let i=0;i<260&&!stop&&bottom<5;i++){
    const atEnd=await exec((first,url)=>{
     if(location.href!==url)return null
     scrollTo({top:first?0:scrollY+innerHeight*.8,behavior:'instant'})
     return scrollY+innerHeight>=document.documentElement.scrollHeight-3
    },[i===0,start[0]])
    if(atEnd===null)break
    await new Promise(done=>setTimeout(done,atEnd?650:300))
    const before=items.length
    progress='Scrolling…';append(await snapshot())
    bottom=atEnd&&before===items.length?bottom+1:0
   }
   progress=bottom===5?'Reached page end':'Partial scan'
  }catch{progress='Partial scan'}
  finally{
   if(start)await exec((url,x,y)=>{if(location.href===url)scrollTo({left:x,top:y,behavior:'instant'})},start).catch(()=>{})
   running=false;more.textContent='Scroll scan';update()
  }
 }
 more.onclick=()=>{if(running){stop=true;more.textContent='Stopping…'}else if(channel)loadChannel();else sweep()}
 if(channel)await loadChannel()
 else append(await snapshot())
 $('#send').onclick=async()=>{
  try{
   sent=true;$('#send').disabled=true
   const r=await chrome.runtime.sendNativeMessage('app.inputindex.chrome',{page:tab.url,items:selected().map(item=>item.target?{preview:item.target,detail:'',variants:[]}:item)})
   if(!r.ok)throw Error(r.error)
   $('p').textContent='Queued in Input Index'
   if(r.job){
    for(let attempt=0;attempt<50;attempt++){
     await new Promise(done=>setTimeout(done,attempt<5?800:2400))
     if(!sent)return
     const state=await chrome.runtime.sendNativeMessage('app.inputindex.chrome',{action:'status',job:r.job})
     if(!state.ok||state.remaining==null)continue
     $('p').textContent=state.saved+' saved · '+state.remaining+' queued'+
      (state.preview?' · '+state.preview+' preview only':'')+
      (state.failed?' · Retry in Import activity':'')
     if(!state.remaining)break
    }
   }
  }catch(e){sent=false;update();$('p').textContent=/native messaging|native host|native application/i.test(e.message)?'In Input Index, open settings → Connect Chrome extension, then reopen this popup.':e.message}
 }
}
scan().catch(e=>{$('p').textContent=/native messaging|native host|native application/i.test(e.message)?'In Input Index, open settings → Connect Chrome extension, then reopen this popup.':e.message;$('#send').textContent='Open a web page to scan'})
