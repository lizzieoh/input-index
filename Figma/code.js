figma.showUI(__html__,{width:320,height:300})
const page=figma.currentPage
let board
figma.ui.onmessage=async function(m){
 try{
  if(figma.currentPage.id!==page.id)throw Error('Return to the original page to continue.')
  if(!board||board.removed){
   const frame=figma.createFrame()
   frame.name='Input Index · '+new Date().toLocaleDateString()
   frame.x=Math.max(figma.viewport.center.x,...page.children.filter(n=>n!==frame).map(n=>n.x+n.width+120))
   frame.y=figma.viewport.center.y-180
   frame.resize(1272,360)
   frame.clipsContent=false
   board=frame
  }
  if(board.children.some(n=>n.getPluginData('clip')===m.id)){figma.ui.postMessage({id:m.id});return}
  let fill,poster=m.poster
  if(m.video){
   try{const v=await figma.createVideoAsync(figma.base64Decode(m.bytes));fill={type:'VIDEO',videoHash:v.hash,scaleMode:'FIT'}}
   catch(e){poster=true;m.bytes=m.fallback}
  }
  if(!fill)fill={type:'IMAGE',imageHash:figma.createImage(figma.base64Decode(m.bytes)).hash,scaleMode:'FIT'}
  const i=board.children.length
  const n=figma.createRectangle()
  board.appendChild(n)
  n.resize(288,312);n.x=24+(i%4)*312;n.y=24+Math.floor(i/4)*336
  n.fills=[fill]
  n.name=(poster?'Video still · ':'')+(m.tags.trim()||m.title)
  n.setPluginData('clip',m.id)
  board.resize(1272,n.y+336)
  if(!i)figma.viewport.scrollAndZoomIntoView([board])
  figma.ui.postMessage({id:m.id,poster})
 }catch(e){figma.ui.postMessage({error:String(e),pause:figma.currentPage.id===page.id})}
}
