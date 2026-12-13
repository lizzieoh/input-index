import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

enum CanvasExport {
 private enum Failure: LocalizedError {
  case invalidBoard, missing(String), missingCutout(String), encoding
  var errorDescription:String? {
   switch self {
   case .invalidBoard: return "Couldn’t render this canvas. Check its size and layout."
   case .missing(let name): return "Couldn’t load \(name). Make it available or remove it from the canvas."
   case .missingCutout(let name): return "Couldn’t load the cutout for \(name). Restore its background and remove it again."
   case .encoding: return "Couldn’t create the canvas PNG."
   }
  }
 }

 // Decode one item at a time, rotated according to its metadata, at export resolution.
 private static func image(_ clip:Clip, cutout:Bool, limit:Int) throws -> CGImage {
  let poster=root.appendingPathComponent(".thumbs/\(clip.id).jpg")
  let urls=cutout ? [BoardCutout.url(for:clip)] : (clip.video ? [poster] : [clip.file,poster])
  let options:[CFString:Any]=[
   kCGImageSourceCreateThumbnailFromImageAlways:true,
   kCGImageSourceCreateThumbnailWithTransform:true,
   kCGImageSourceThumbnailMaxPixelSize:limit
  ]
  for url in urls {
   if let source=CGImageSourceCreateWithURL(url as CFURL,nil),
      let image=CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary) {
    return image
   }
  }
  throw cutout ? Failure.missingCutout(clip.name) : Failure.missing(clip.name)
 }

 static func png(_ items:[(clip:Clip, frame:CGRect, rotation:CGFloat, cutout:Bool)],
                 size:CGSize, transparent:Bool = false) throws -> Data {
  let w=size.width,h=size.height
  guard !items.isEmpty,w.isFinite,h.isFinite,w>0,h>0 else{throw Failure.invalidBoard}
  // Cap the backing store for tall boards without cropping anything below the viewport.
  let scale=min(3,16384/max(w,h),sqrt(24_000_000/(w*h)))
  let width=Int(ceil(w*scale)),height=Int(ceil(h*scale))
  let alpha:CGImageAlphaInfo=transparent ? .premultipliedLast : .noneSkipLast
  guard width>0,height>0,let space=CGColorSpace(name:CGColorSpace.sRGB),
        let context=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,
                              space:space,bitmapInfo:alpha.rawValue)
  else{throw Failure.invalidBoard}
  let bounds=CGRect(x:0,y:0,width:width,height:height)
  if transparent { context.clear(bounds) }
  else {
   context.setFillColor(red:1,green:1,blue:1,alpha:1)
   context.fill(bounds)
  }
  context.interpolationQuality = .high
  for (clip,frame,rotation,cutout) in items {
   try autoreleasepool {
    guard rotation.isFinite,frame.width>0,frame.height>0,frame.maxX.isFinite,frame.maxY.isFinite,
          frame.intersects(CGRect(origin:.zero,size:size)) else{throw Failure.invalidBoard}
    let limit=Int(ceil(min(16384,max(frame.width,frame.height)*scale)))
    let source=try image(clip,cutout:cutout,limit:max(1,limit))
    let fit=scale*min(frame.width/CGFloat(source.width),frame.height/CGFloat(source.height))
    let dw=CGFloat(source.width)*fit,dh=CGFloat(source.height)*fit
    // Invert the board's clockwise angle because Quartz has an upward Y axis.
    context.saveGState()
    context.translateBy(x:frame.midX*scale,y:CGFloat(height)-frame.midY*scale)
    context.rotate(by:-rotation)
    context.draw(source,in:CGRect(x:-dw/2,y:-dh/2,width:dw,height:dh))
    context.restoreGState()
   }
  }
  let data=NSMutableData()
  guard let bitmap=context.makeImage(),
        let output=CGImageDestinationCreateWithData(data,UTType.png.identifier as CFString,1,nil)
  else{throw Failure.encoding}
  CGImageDestinationAddImage(output,bitmap,nil)
  guard CGImageDestinationFinalize(output) else{throw Failure.encoding}
  return data as Data
 }
}
