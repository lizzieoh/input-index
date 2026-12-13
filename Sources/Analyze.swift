import Vision
import AppKit
struct Analysis:Codable {
 var words:[String]
 var colors:[String]
}
func analyze(_ url:URL)throws -> Analysis {
 let request=VNClassifyImageRequest()
 try VNImageRequestHandler(url:url).perform([request])
 var words=[String]()
 for r in request.results ?? [] where r.confidence>0.19 {
  let word=r.identifier.replacingOccurrences(of:"_",with:" ").lowercased()
  if !words.contains(word) && words.count<6 {words.append(word)}
 }
 guard let image=NSImage(contentsOf:url)?.cgImage(forProposedRect:nil,context:nil,hints:nil) else{throw CocoaError(.fileReadCorruptFile)}
 var px=[UInt8](repeating:0,count:64*64*4)
 px.withUnsafeMutableBytes{bytes in
  let ctx=CGContext(data:bytes.baseAddress,width:64,height:64,bitsPerComponent:8,bytesPerRow:256,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
  ctx.draw(image,in:CGRect(x:0,y:0,width:64,height:64))
 }
 var bins=[Int:[Int]]()
 for i in stride(from:0,to:px.count,by:4){
  let k=Int(px[i]/40)*100+Int(px[i+1]/40)*10+Int(px[i+2]/40)
  var v=bins[k] ?? [0,0,0,0]
  for j in 0...2{v[j]+=Int(px[i+j])}
  v[3]+=1;bins[k]=v
 }
 var colors=[[Int]]()
 for bin in bins.values.sorted(by:{$0[3]>$1[3]}) where bin[3]>12 && colors.count<7 {
  let c=bin.prefix(3).map{$0/bin[3]}
  if colors.contains(where:{old in zip(old,c).map{abs($0-$1)}.reduce(0,+)<92}){continue}
  colors.append(c)
  let ns=NSColor(srgbRed:CGFloat(c[0])/255,green:CGFloat(c[1])/255,blue:CGFloat(c[2])/255,alpha:1)
  let hue=ns.hueComponent*360
  let names=["red","orange","yellow","green","green","teal","cyan","blue","blue","purple","pink","pink","red"]
  let name=ns.brightnessComponent<0.17 ? "black" : ns.saturationComponent<0.13 ? (ns.brightnessComponent>0.91 ? "white":"gray") : names[Int((hue+15)/30)]
  if colors.count<=3 && !words.contains(name){words.append(name)}
 }
 return Analysis(words:words,colors:colors.map{String(format:"#%02X%02X%02X",$0[0],$0[1],$0[2])})
}
