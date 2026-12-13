import SwiftUI
import UniformTypeIdentifiers
final class ClipDragView:NSView,NSDraggingSource{
 var clips:[Clip]=[]
 var click:((Int)->Void)?
 var begin:(()->Void)?
 var end:(()->Void)?
 var origin:NSPoint?
 override func mouseDown(with e:NSEvent){origin=e.locationInWindow}
 override func mouseUp(with e:NSEvent){if origin != nil{click?(e.clickCount)};origin=nil}
 override func mouseDragged(with e:NSEvent){
  guard let p=origin,hypot(p.x-e.locationInWindow.x,p.y-e.locationInWindow.y)>4,!clips.isEmpty else{return}
  origin=nil
  let point=convert(e.locationInWindow,from:nil)
  let items=clips.enumerated().map{i,c in
   let drag=NSDraggingItem(pasteboardWriter:c.file as NSURL)
   let offset=CGFloat(min(i,3))*4
   let image=thumb(c) ?? NSWorkspace.shared.icon(forFile:c.file.path)
   let size=NSSize(width:78*min(1,ratio(c)),height:78/max(1,ratio(c)))
   drag.setDraggingFrame(NSRect(x:point.x-size.width/2+offset,y:point.y-size.height/2+offset,width:size.width,height:size.height),contents:image)
   return drag
  }
  begin?()
  let session=beginDraggingSession(with:items,event:e,source:self)
  session.draggingFormation = .stack
 }
 func draggingSession(_ session:NSDraggingSession,sourceOperationMaskFor context:NSDraggingContext)->NSDragOperation{.copy}
 func draggingSession(_ session:NSDraggingSession,endedAt screenPoint:NSPoint,operation:NSDragOperation){end?()}
}
struct FileGrip:NSViewRepresentable{
 let clips:[Clip]
 var click:(Int)->Void
 var begin:()->Void
 var end:()->Void
 func makeNSView(context:Context)->ClipDragView{ClipDragView()}
 func updateNSView(_ v:ClipDragView,context:Context){v.clips=clips;v.click=click;v.begin=begin;v.end=end}
}
