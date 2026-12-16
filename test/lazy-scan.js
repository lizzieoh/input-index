const assert=require('node:assert/strict'),fs=require('node:fs')
const collect=new Function('location','document',fs.readFileSync('Chrome/scan.js','utf8')+';return collect()')
const href='https://example.org/gallery/'
function image(n,set){
 const src='https://example.org/blank.jpg',lazy='https://example.org/'+n+'.png'
 return {tagName:'IMG',src,currentSrc:src,naturalWidth:1,getAttribute:k=>({'data-src':lazy,'data-srcset':set})[k],
 closest:q=>q==='a[href]'&&set?{getAttribute:k=>k==='href'?'/page/'+n:''}:null}
}
const entries=collect({href},{baseURI:href,querySelectorAll:q=>q.startsWith('img')?[image(1),image(2),image(1,'/1.png 40w, /1large.png 900w')]:[]})
assert.equal(entries.length,2)
assert.equal(entries[0].detail,'https://example.org/page/1')
assert.deepEqual(entries[0].variants,['https://example.org/1large.png'])
assert(entries.every(item=>!item.skip&&!item.preview.includes('blank')))
console.log('Shared lazy placeholders and merged full-size candidates passed')
