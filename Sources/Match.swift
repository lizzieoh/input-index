import AppKit
import ImageIO
struct PrintKey {
 let area:Int
 let aspect:Double
 let pixels:[UInt8]
 init?(_ clip:Clip){
  let d=clip.size.components(separatedBy:" × ").compactMap{Int($0)}
  guard d.count==2,d[1]>0,!clip.video,["jpg","jpeg","png","bmp","heic","avif","webp"].contains((clip.name as NSString).pathExtension.lowercased()),
        let source=CGImageSourceCreateWithURL((Cloud.enabled ? root.appendingPathComponent(".thumbs/"+clip.id+".jpg"):clip.file) as CFURL,nil),CGImageSourceGetCount(source)==1,
        let img=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:192] as CFDictionary) else{return nil}
  area=d[0]*d[1];aspect=Double(d[0])/Double(d[1])
  var buf=[UInt8](repeating:0,count:64*64*4)
  buf.withUnsafeMutableBytes{ptr in
   let ctx=CGContext(data:ptr.baseAddress,width:64,height:64,bitsPerComponent:8,bytesPerRow:256,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
   ctx.interpolationQuality = .high
   ctx.draw(img,in:CGRect(x:0,y:0,width:64,height:64))
  }
  pixels=buf
 }
 func score(_ b:PrintKey)->(Double,Int){
  var sum=0,peak=0
  for i in pixels.indices{
   let delta=abs(Int(pixels[i])-Int(b.pixels[i]))
   sum+=delta;peak=max(peak,delta)
   if sum>50000{return (100,peak)}
  }
  return (Double(sum)/12288,peak)
 }
 func matches(_ b:PrintKey)->Bool{
  guard abs(aspect/b.aspect-1)<0.008 else{return false}
  let (mean,peak)=score(b)
  return mean<3.5 && peak<50
 }
}
extension Library {
 func merge(_ a:Clip,_ b:Clip)->Clip{
  let better=(prints[a.id]?.area ?? 0)>=(prints[b.id]?.area ?? 0)
  var keep=better ? a:b
  let other=better ? b:a
  keep.star = keep.star || other.star
  if let note=other.notes,!note.isEmpty,keep.notes != note{
   keep.notes=[keep.notes ?? "",note].filter{!$0.isEmpty}.joined(separator:"\n")
  }
  if !other.tags.isEmpty && keep.tags != other.tags{keep.tags=[keep.tags,other.tags].filter{!$0.isEmpty}.joined(separator:", ")}
  keep.related=Array(Set((keep.related ?? [])+(other.related ?? [])+[other.source,other.url]).subtracting([keep.source,keep.url]))
  if FileManager.default.fileExists(atPath:outbox.appendingPathComponent(other.id+".clip").path){send(keep)}
  prints[other.id]=nil
  return keep
 }
 func consolidate(){
  var output=[Clip]()
  for c in clips{
   if let key=PrintKey(c){
    prints[c.id]=key
    if !Cloud.enabled,let i=output.firstIndex(where:{$0.saveFolder==c.saveFolder && prints[$0.id]?.matches(key)==true}){
     output[i]=merge(output[i],c);continue
    }
   }
   output.append(c)
  }
  if output.count<clips.count{
   do{
    let backup=root.appendingPathComponent(".before-merge-"+UUID().uuidString+".json")
    try FileManager.default.copyItem(at:indexFile,to:backup)
    status="Grouped \(clips.count-output.count) duplicates"
    clips=output;persist()
   }catch{errors.append(error.localizedDescription)}
  }
 }
 func accept(_ clip:Clip){
  if clips.contains(where:{$0.id==clip.id}){status="Already saved";return}
  var c=clip
  if let key=PrintKey(clip){
   prints[c.id]=key
   if let i=clips.firstIndex(where:{$0.saveFolder==c.saveFolder && prints[$0.id]?.matches(key)==true}){
    let old=clips[i]
    c=merge(old,c)
    clips[i]=c;persist()
    if old.id==c.id{status="Kept existing resolution";return}
    status="Upgraded to "+c.size
    tag(c)

    if autoFigma{send(c)}
    return
   }
  }
  clips.insert(c,at:0);persist();status="Saved "+c.name;tag(c)

  if autoFigma{send(c)}
 }
}
