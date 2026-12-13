import SwiftUI
import AVFoundation
import ImageIO

actor ScrubSource {
 let url:URL
 private var gif:CGImageSource?
 private var ends=[Double]()
 private var generator:AVAssetImageGenerator?
 private var duration=0.0
 init(_ url:URL){self.url=url}
 func frame(_ fraction:Double) async throws -> (CGImage,Double)? {
  try Task.checkCancellation()
  if url.pathExtension.lowercased()=="gif" {
   if gif==nil{
    guard let source=CGImageSourceCreateWithURL(url as CFURL,nil) else{return nil}
    for i in 0..<CGImageSourceGetCount(source){
     let props=CGImageSourceCopyPropertiesAtIndex(source,i,nil) as? [CFString:Any]
     let dict=props?[kCGImagePropertyGIFDictionary] as? [CFString:Any]
     let delay=(dict?[kCGImagePropertyGIFUnclampedDelayTime] ?? dict?[kCGImagePropertyGIFDelayTime]) as? Double ?? 0.1
     duration += delay<0.011 ? 0.1:delay
     ends.append(duration)
    }
    gif=source
   }
   guard let source=gif,!ends.isEmpty else{return nil}
   let t=duration*fraction
   let i=ends.firstIndex{$0>t} ?? ends.count-1
   let opts=[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:600] as CFDictionary
   guard let image=CGImageSourceCreateThumbnailAtIndex(source,i,opts) else{return nil}
   return (image,t)
  }
  if generator==nil{
   let asset=AVURLAsset(url:url)
   let d=try await asset.load(.duration).seconds
   try Task.checkCancellation()
   guard d.isFinite,d>0 else{return nil}
   duration=d
   let gen=AVAssetImageGenerator(asset:asset)
   gen.appliesPreferredTrackTransform=true
   gen.maximumSize=CGSize(width:640,height:640)
   gen.requestedTimeToleranceBefore=CMTime(seconds:0.12,preferredTimescale:600)
   gen.requestedTimeToleranceAfter=gen.requestedTimeToleranceBefore
   generator=gen
  }
  guard let gen=generator else{return nil}
  let t=min(duration*fraction,max(0,duration-0.04))
  let image=try await gen.image(at:CMTime(seconds:t,preferredTimescale:600)).image
  return (image,t)
 }
}

private struct ScrubTile:ViewModifier {
 let url:URL
 let enabled:Bool
 let hovered:Bool
 @LocalState private var fraction:Double?
 @LocalState private var image:CGImage?
 @LocalState private var seconds=0.0
 @LocalState private var source:ScrubSource?
 private func stop(){fraction=nil;image=nil;source=nil}
 private var stamp:String{
  let n=Int(seconds*100)
  return String(format:"%02d:%02d.%02d",n/6000,n/100%60,n%100)
 }
 @LocalState private var width:CGFloat=1
 func body(content:Content)->some View{
  content.overlay{
   GeometryReader{g in
   ZStack(alignment:.topLeading){
    Color.clear
    if let image,let f=fraction,enabled{
     Image(decorative:image,scale:1).resizable().scaledToFill().frame(width:g.size.width,height:g.size.height).clipped()
     VStack(alignment:.trailing,spacing:4){
      Spacer()
      Text(stamp).monospacedDigit().padding(.horizontal,5).padding(.vertical,3).background(.black.opacity(0.62),in:RoundedRectangle(cornerRadius:4)).padding(.trailing,6)
      ZStack(alignment:.leading){
       Color.black.opacity(0.35)
       Color.white.frame(width:g.size.width*f)
      }.frame(height:3)
     }
    }
    if !hovered || g.size.width>175{
     Text(url.pathExtension.uppercased()).padding(.horizontal,4).padding(.vertical,2).background(.black.opacity(0.55),in:RoundedRectangle(cornerRadius:4)).padding(6)
    }
   }.font(.system(size:10,weight:.semibold)).foregroundStyle(.white)
   }.allowsHitTesting(false)
  }
  .onGeometryChange(for:CGFloat.self){$0.size.width}action:{width=$0}
  .contentShape(Rectangle())
   .onContinuousHover{phase in
    guard case let .active(point)=phase,enabled,NSEvent.pressedMouseButtons==0 else{stop();return}
    fraction=min(1,max(0,point.x/max(1,width)))
   }
  .task(id:fraction != nil){
   guard fraction != nil else{return}
   let reader=ScrubSource(url)
   source=reader
   var previous:Double?
   while !Task.isCancelled,source===reader,let f=fraction{
    if previous != f{
     previous=f
     if let (frame,t)=try? await reader.frame(f),!Task.isCancelled,source===reader{
      image=frame;seconds=t
     }
    }
    try? await Task.sleep(for:.milliseconds(28))
   }
  }
  .onChange(of:enabled){_,on in if !on{stop()}}
  .onChange(of:hovered){_,on in if !on{stop()}}
  .onDisappear{stop()}
 }
}
extension View{
 @ViewBuilder func scrubPreview(_ clip:Clip,enabled:Bool,hovered:Bool)->some View{
  if clip.video || (clip.name as NSString).pathExtension.lowercased()=="gif" {
   self.modifier(ScrubTile(url:clip.file,enabled:enabled,hovered:hovered))
  }else{self}
 }
}
