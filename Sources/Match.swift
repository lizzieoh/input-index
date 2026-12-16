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
  if !better{
   keep.replaces=Array(Set((a.replaces ?? [])+[a.id]).subtracting([keep.id]))
  }
  return keep
 }
 func prepareFingerprints(){
  // The archive is already consolidated. Never silently mutate the catalog at launch.
  fingerprintRevision+=1
  let version=fingerprintRevision,snapshot=clips
  preparingPrints=true
  queue.async{
   var prepared=[String:PrintKey]()
   for clip in snapshot{autoreleasepool{prepared[clip.id]=PrintKey(clip)}}
   let keys=prepared
   DispatchQueue.main.async{
    guard version==self.fingerprintRevision else{return}
    self.prints=keys
    self.preparingPrints=false
    self.receive()
   }
  }
 }
 func duplicateIndex(_ incoming:Clip)->Int?{
  guard let key=PrintKey(incoming) else{return nil}
  prints[incoming.id]=key
  return clips.firstIndex{$0.saveFolder==incoming.saveFolder && prints[$0.id]?.matches(key)==true}
 }
 func accept(_ input:Clip)throws->Clip{
  if let c=clips.first(where:{$0.id==input.id}){status="Already saved";return c}
  guard input.valid else{throw LibraryError("Invalid media record.")}
  var c=input
  c.instance=UUID()
  if let i=duplicateIndex(c){
   let old=clips[i]
   c=merge(old,c)
   let upgraded=c.id != old.id
   let discarded=upgraded ? old:input
   let queued=upgraded && FigmaQueue.files(old.id,in:outbox).contains{$0.pathExtension=="clip"}
   if upgraded && Cloud.pinned(old.id){
    try FileManager.default.createDirectory(at:Cloud.pin(c.id).deletingLastPathComponent(),withIntermediateDirectories:true)
    try Data().write(to:Cloud.pin(c.id),options:.atomic)
   }
   var next=clips
   next[i]=c
   guard commit(next,checkpoint:upgraded) else{throw LibraryError("Library update paused.")}
   prints[discarded.id]=nil
   status=upgraded ? "Upgraded to "+c.size:"Kept existing resolution"
   if upgraded {
    if queued || autoFigma {send(c)}
    do {try FigmaQueue.cancel(old.id,in:outbox)}catch{errors.append(error.localizedDescription)}
    tag(c)
   }
   finishUpgrade(c,discarded)
   return c
  }
  var next=clips
  next.insert(c,at:0)
  guard commit(next) else{throw LibraryError("Library update paused.")}
  status="Saved "+c.name
  tag(c)
  if autoFigma{send(c)}
  return c
 }
 private func finishUpgrade(_ keep:Clip,_ old:Clip){
  storageQueue.async{
   let fm=FileManager.default
   do{
    if fm.fileExists(atPath:BoardCutout.url(for:old).path) {
     _=try BoardCutout.create(for:keep)
    }
    // Only retire copies this importer created, after verifying the winning original.
    guard old.managed==true,old.id != keep.id,old.name.contains("-"+old.id.prefix(16)+".") else{return}
    try Cloud.verify(keep.file,keep.id)
    if Cloud.enabled && keep.saveFolder==nil{
     let remote=Cloud.folder.appendingPathComponent(keep.name)
     if !fm.fileExists(atPath:remote.path){try Cloud.sync(keep.name,keep.id)}
     try Cloud.verify(remote,keep.id)
    }
    let rows=try Catalog.decode(Data(contentsOf:indexFile))
    guard rows.contains(where:{$0.id==keep.id}), !rows.contains(where:{$0.id==old.id}) else{return}
    let candidates=Cloud.enabled && old.saveFolder==nil
     ? [root.appendingPathComponent(old.name),Cloud.folder.appendingPathComponent(old.name)] : [old.file]
    for file in candidates where fm.fileExists(atPath:file.path){
     try Cloud.verify(file,old.id)
     try fm.trashItem(at:file,resultingItemURL:nil)
    }
    if Cloud.pinned(old.id){try fm.removeItem(at:Cloud.pin(old.id))}
   }catch{
    DispatchQueue.main.async{self.errors.append("Check the previous version of "+old.name+" • "+error.localizedDescription)}
   }
  }
 }
}
