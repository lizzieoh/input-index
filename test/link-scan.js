const assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm')
const link='https://www.pinterest.com/pin/12345/',page='https://www.pinterest.com/'
const preview='https://i.pinimg.com/236x/e4/b9/71/e4b9717d31b795775e948b75450e6a0f.jpg'
const box=(left=0)=>({left,right:left+230,top:0,bottom:300,width:230,height:300})
const base={closest:()=>null,getAttribute:()=>null,getBoundingClientRect:()=>box(),querySelectorAll:()=>[],contains:()=>false}
const img={...base,tagName:'IMG',src:preview,getAttribute:k=>k==='srcset'?preview+' 236w, '+preview.replace('236x','736x')+' 736w':null}
const neighbor={...img,src:'https://example.org/wrong.jpg',getBoundingClientRect:()=>box(235)}
const a={...base,href:link,matches:()=>true,parentElement:{querySelectorAll:()=>[neighbor,img]}}
let clicked,menu,item,installed,checks=0
const chrome={runtime:{onInstalled:{addListener:f=>installed=f},openOptionsPage:()=>checks++,sendNativeMessage:async(_,msg)=>{item=msg.items[0];return {ok:true}}},scripting:{executeScript:async({func,args})=>[{result:func(...args)}]},contextMenus:{removeAll:f=>f(),create:x=>{if(x.id==='save')menu=x},onClicked:{addListener:f=>clicked=f}},action:{setTitle(){},setBadgeText(){}}}
const document={baseURI:page,querySelectorAll:()=>[a],elementsFromPoint:()=>[a]}
const ctx={URL,chrome,document,location:{href:page},getComputedStyle:()=>({backgroundImage:'none'}),importScripts(){}}
vm.runInNewContext(['scan','worker'].map(x=>fs.readFileSync(__dirname+'/../Chrome/'+x+'.js','utf8')).join('\n'),ctx)
;(async()=>{
 installed({reason:'install'})
 installed({reason:'update'})
 assert.equal(checks,1)
 assert(menu.contexts.includes('link'))
 await clicked({menuItemId:'save',pageUrl:page,linkUrl:link},{id:1})
 assert.equal(item.preview,preview);assert.equal(item.detail,link);assert.equal(item.variants[0],preview.replace('236x','736x'))
 assert.equal(ctx.collect({link:'https://example.org/about'}),null)
 console.log(JSON.stringify(item))
})()
