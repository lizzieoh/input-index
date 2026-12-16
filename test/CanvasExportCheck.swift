import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
struct Clip {
 let id:String,video:Bool
 var name:String{"clip\(id).png"}
 var file:URL{root.appendingPathComponent(name)}
 var poster:URL{root.appendingPathComponent(".thumbs/\(id).jpg")}
}
enum BoardCutout {
 static func url(for clip:Clip) -> URL { root.appendingPathComponent("cutout-\(clip.id).png") }
}
@main struct Check {
 static func fixture(_ url:URL,_ colors:[(CGFloat,CGFloat,CGFloat)],width:Int=40,height:Int=40,format:UTType = .png,leftHalf:Bool = false) {
  let dest=CGImageDestinationCreateWithURL(url as CFURL,format.identifier as CFString,colors.count,nil)!
  for (r,g,b) in colors{
   let alpha:CGImageAlphaInfo=leftHalf ? .premultipliedLast : .noneSkipLast
   let ctx=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:alpha.rawValue)!
   ctx.clear(CGRect(x:0,y:0,width:width,height:height))
   ctx.setFillColor(red:r,green:g,blue:b,alpha:1)
   ctx.fill(CGRect(x:0,y:0,width:leftHalf ? width/2 : width,height:height))
   CGImageDestinationAddImage(dest,ctx.makeImage()!,nil)
  }
  precondition(CGImageDestinationFinalize(dest))
 }
 static func sample(_ image:CGImage, x:Int,y:Int,rgba:Bool = false)->[Int] {
  let tiny=image.cropping(to:CGRect(x:x*3,y:y*3,width:1,height:1))!
  let ctx=CGContext(data:nil,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
  ctx.clear(CGRect(x:0,y:0,width:1,height:1))
  ctx.draw(tiny,in:CGRect(x:0,y:0,width:1,height:1))
  return Array(UnsafeBufferPointer(start:ctx.data!.assumingMemoryBound(to:UInt8.self),count:rgba ? 4 : 3)).map{Int($0)>128 ? 1:0}
 }
 static func main()throws{
  let fm=FileManager.default
  try fm.createDirectory(at:root.appendingPathComponent(".thumbs"),withIntermediateDirectories:true)
  defer{try? fm.removeItem(at:root)}
  let a=Clip(id:"a",video:false),b=Clip(id:"b",video:true),c=Clip(id:"c",video:false),d=Clip(id:"d",video:false)
  fixture(a.file,[(1,0,0)],width:80)
  fixture(a.poster,[(0,0,0)],format:.jpeg)
  fixture(b.poster,[(0,0,1)],format:.jpeg)
  fixture(c.file,[(0,1,0),(1,0,1)],format:.gif)
  fixture(d.poster,[(1,1,0)],format:.jpeg)
  fixture(d.file,[(1,1,0)])
  let items:[(Clip,CGRect,CGFloat,Bool)]=[
   (a,CGRect(x:0,y:0,width:80,height:80),0,false),
   (b,CGRect(x:40,y:40,width:40,height:40),0,false),
   (c,CGRect(x:100,y:100,width:40,height:40),0,false),
   (d,CGRect(x:150,y:150,width:30,height:30),0,false)]
  let png=try CanvasExport.png(items,size:CGSize(width:200,height:200))
  let src=CGImageSourceCreateWithData(png as CFData,nil)!
  precondition(CGImageSourceGetType(src) as String? == "public.png")
  let bitmap=CGImageSourceCreateImageAtIndex(src,0,nil)!
  precondition(bitmap.width==600 && bitmap.height==600)
  precondition(sample(bitmap,x:10,y:10)==[1,1,1])
  precondition(sample(bitmap,x:10,y:30)==[1,0,0])
  precondition(sample(bitmap,x:46,y:46)==[0,0,1])
  precondition(sample(bitmap,x:110,y:110)==[0,1,0])
  precondition(sample(bitmap,x:170,y:170)==[1,1,0])
  precondition(sample(bitmap,x:10,y:170)==[1,1,1])
  // Cropping a rotated selection can put the original frame outside the output.
  let rotated:[(Clip,CGRect,CGFloat,Bool)]=[(a,CGRect(x:-20,y:20,width:80,height:40),.pi/2,true)]
  let selection=CGSize(width:40,height:80)
  do{_=try CanvasExport.png(rotated,size:selection);fatalError("missing cutout silently replaced by original")}
  catch{precondition(error.localizedDescription.contains("cutout") && error.localizedDescription.contains(a.name))}
  fixture(BoardCutout.url(for:a),[(0,1,1)],width:80,leftHalf:true)
  for transparent in [true,false] {
   let data=try CanvasExport.png(rotated,size:selection,transparent:transparent)
   let result=CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(data as CFData,nil)!,0,nil)!
   precondition(result.width==120 && result.height==240)
   precondition(sample(result,x:20,y:10,rgba:true)==[0,1,1,1]) // left rotates up
   precondition(sample(result,x:20,y:70,rgba:true)==(transparent ? [0,0,0,0] : [1,1,1,1]))
  }
  let layered=try CanvasExport.png([
   (b,CGRect(x:0,y:0,width:100,height:100),0,false),
   (a,CGRect(x:10,y:30,width:80,height:40),.pi/4,true),
   (c,CGRect(x:75,y:5,width:20,height:20),0,false)
  ],size:CGSize(width:100,height:100))
  let layers=CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(layered as CFData,nil)!,0,nil)!
  precondition(sample(layers,x:30,y:30)==[0,1,1])
  precondition(sample(layers,x:70,y:70)==[0,0,1]) // transparent side reveals blue poster
  precondition(sample(layers,x:85,y:15)==[0,1,0]) // rotation does not leak to next layer
  let tall=try CanvasExport.png([(a,CGRect(x:0,y:79920,width:80,height:80),0,false)],size:CGSize(width:1000,height:80000))
  let dimensions=CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithData(tall as CFData,nil)!,0,nil) as! [CFString:Any]
  precondition(dimensions[kCGImagePropertyPixelHeight] as! Int == 16384)
  try fm.removeItem(at:d.file)
  do{_=try CanvasExport.png(items,size:CGSize(width:200,height:200)); fatalError("missing item silently dropped")}catch{precondition(error.localizedDescription.contains(d.name))}
  print("Validated PNG rotation, cutout alpha, white canvas, ordering, aspect fit, GIF and movie posters, missing-file behavior and tall canvas cap")
 }
}
