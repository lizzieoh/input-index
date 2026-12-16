const {readFileSync}=require('fs'),assert=require('assert')
const collect=new Function('location','document',readFileSync(__dirname+'/../Chrome/scan.js','utf8')+';return collect()')
function scan(href){
 const nodes=[{tagName:'VIDEO',currentSrc:'blob:'+href,closest:()=>null,getAttribute:()=>null},{tagName:'IMG',src:'https://example.org/a.jpg',closest:()=>null,getAttribute:()=>null}]
 return collect({href},{baseURI:href,querySelectorAll:q=>q.startsWith('img')?nodes:[]})
}
for(const path of ['watch?v=qH6X_-xSpsg&list=abc','shorts/qH6X_-xSpsg']){
 const items=scan('https://www.youtube.com/'+path)
 assert.equal(items.filter(i=>!i.skip).length,1)
 assert(items[0].video && items[0].poster && items[0].preview==='https://www.youtube.com/watch?v=qH6X_-xSpsg')
}
assert.equal(scan('https://example.org/')[0].preview,'https://example.org/')
