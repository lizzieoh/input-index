const vm=require('vm'),fs=require('fs'),assert=require('assert')
const page={children:[{x:0,y:0,width:100}]}
let last
const figma={currentPage:page,showUI(){},ui:{postMessage(m){last=m}},viewport:{center:{x:0,y:0},scrollAndZoomIntoView(){}},createFrame(){let frame={children:[],appendChild(n){this.children.push(n)},resize(w,h){this.height=h}};page.children.push(frame);return frame},createRectangle(){return{resize(){},setPluginData(k,v){this[k]=v},getPluginData(k){return this[k]}}},base64Decode(s){return Buffer.from(s,'base64')},createImage(){return{hash:'img'}},async createVideoAsync(){return {hash:'vid'}}}
vm.runInNewContext(fs.readFileSync('Figma/code.js','utf8'),{figma,__html__:''})
;(async()=>{
for(let id of ['a','a','b','c','d','e']){await figma.ui.onmessage({id,bytes:'YQ==',video:id==='b',tags:'sky'});assert.equal(last.id,id)}
assert.equal(page.children.length,2);let b=page.children[1];assert.equal(b.children.length,5);assert.equal(b.children[1].fills[0].type,'VIDEO');assert.equal(b.children[4].y,360)
console.log('Mock Figma layout, video, and duplicate checks passed')
})()
