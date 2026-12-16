importScripts('scan.js')
chrome.runtime.onInstalled.addListener(({reason})=>{
 if(reason==='install') chrome.runtime.openOptionsPage()
 chrome.contextMenus.removeAll(()=>{
  chrome.contextMenus.create({id:'save',title:'Save full size to Input Index',contexts:['image','video','link']})
  chrome.contextMenus.create({id:'video',title:'Save page video to Input Index',contexts:['page']})
 })
})
chrome.contextMenus.onClicked.addListener(async(info,tab)=>{
 try{
  let item={preview:info.menuItemId==='video'?info.pageUrl:info.srcUrl,variants:[],detail:''}
  if(!info.srcUrl && info.menuItemId==='save'){
   const link=info.linkUrl
   if(!/^https?:/i.test(link||''))throw Error('No web image at this link')
   const target={tabId:tab.id,frameIds:[info.frameId||0]}
   const result=await chrome.scripting.executeScript({target,func:collect,args:[{link}]})
   item=result[0]?.result
   if(!item?.preview)throw Error('No thumbnail found. Right-click the image itself.')
  }else if(info.mediaType==='image'){
   try{item=(await chrome.scripting.executeScript({target:{tabId:tab.id,frameIds:[info.frameId||0]},func:collect,args:[info.srcUrl]}))[0].result||item}catch{}
   if(!item.detail&&/^https?:/.test(info.linkUrl||''))item.detail=info.linkUrl
  }
  if(item.preview?.startsWith('blob:'))item.preview=info.pageUrl
  const r=await chrome.runtime.sendNativeMessage('app.inputindex.chrome',{page:info.pageUrl,items:[item]})
  if(!r.ok)throw Error(r.error)
  await chrome.action.setTitle({title:'Queued in Input Index',tabId:tab.id})
  await chrome.action.setBadgeText({text:'…',tabId:tab.id})
  if(r.job)for(let n=0;n<10;n++){
   await new Promise(done=>setTimeout(done,1600))
   const result=await chrome.runtime.sendNativeMessage('app.inputindex.chrome',{action:'status',job:r.job})
   if(!result.ok||result.remaining!==0)continue
   const message=result.preview?'Preview only. Open the original and retry.':result.failed?'Check Import activity in Input Index':'Saved in Input Index'
   await chrome.action.setTitle({title:message,tabId:tab.id})
   await chrome.action.setBadgeText({text:result.failed?'!':'✓',tabId:tab.id})
   break
  }
 }catch(e){await chrome.action.setBadgeText({text:'!',tabId:tab.id});chrome.action.setTitle({title:e.message,tabId:tab.id})}
})
