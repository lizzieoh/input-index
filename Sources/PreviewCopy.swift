import SwiftUI
import AppKit
import QuickLookUI
import ImageIO
import UniformTypeIdentifiers

enum ImageClipboard {
 struct Payload {
  let original:String
  let data:Data
  let png:Data?
  let location:String
  func write(to board:NSPasteboard)->Bool {
   let item=NSPasteboardItem()
   item.setData(data,forType:NSPasteboard.PasteboardType(original))
   if let png{item.setData(png,forType:.png)}
   item.setString(location,forType:.fileURL)
   board.clearContents()
   return board.writeObjects([item])
  }
 }
 static func prepare(_ url:URL)->Payload? {
  guard url.isFileURL,let data=try? Data(contentsOf:url,options:.mappedIfSafe),
        let source=CGImageSourceCreateWithData(data as CFData,nil),
        let type=CGImageSourceGetType(source) else{return nil}
  var png:Data?
  if type as String != NSPasteboard.PasteboardType.png.rawValue,
     let image=CGImageSourceCreateImageAtIndex(source,0,nil){
   png=NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])
  }
  return Payload(original:type as String,data:data,png:png,location:url.absoluteString)
 }
 static func copy(_ url:URL,to board:NSPasteboard)->Bool {
  prepare(url)?.write(to:board) ?? false
 }
}


private struct QuickImage:NSViewRepresentable {
 let file:URL
 func makeNSView(context:Context)->QLPreviewView{
  let view=QLPreviewView(frame:.zero,style:.normal)!
  view.autostarts=true
  view.previewItem=file as NSURL
  return view
 }
 func updateNSView(_ view:QLPreviewView,context:Context){}
 static func dismantleNSView(_ view:QLPreviewView,coordinator:()){view.close()}
}

struct ImagePreview:View{
 let clip:Clip
 @Environment(\.dismiss) private var dismiss
 @SwiftUIState private var copied=false
 @SwiftUIState private var failed=false
 @SwiftUIState private var copying=false
 typealias SwiftUIState<T> = SwiftUI.State<T>
 var body:some View{
  let area=NSScreen.main?.visibleFrame.size ?? CGSize(width:1100,height:800)
  let h=min(850,area.height*0.76)
  let w=min(max(460,h*ratio(clip)),area.width*0.82)
  VStack(spacing:0){
   HStack(spacing:14){
    Button{dismiss()}label:{Image(systemName:"xmark.circle.fill")}.keyboardShortcut(.cancelAction).help("Close")
    Text(clip.name).lineLimit(1).truncationMode(.middle)
    Spacer()
    if failed{Text("Copy failed").foregroundStyle(.secondary)}
    ShareLink(item:clip.file){Image(systemName:"square.and.arrow.up")}
    Button("Open with Preview"){
     if let app=NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.apple.Preview"){
      NSWorkspace.shared.open([clip.file],withApplicationAt:app,configuration:.init())
     }else{NSWorkspace.shared.open(clip.file)}
    }.buttonStyle(.bordered)
   }.buttonStyle(.plain).padding(.horizontal,12).frame(height:40)
   let height=min(h,max(240,w/ratio(clip)+32))
   QuickImage(file:clip.file).frame(width:w,height:height)
    .overlay(alignment:.topTrailing){
    Button{
     let expected=NSPasteboard.general.changeCount,source=clip
     copying=true;failed=false
     Task { @MainActor in
      defer{copying=false}
      let payload=await Task.detached(priority:.userInitiated){() -> ImageClipboard.Payload? in
       do{try Cloud.verify(source.file,source.id);return ImageClipboard.prepare(source.file)}
       catch{return nil}
      }.value
      guard let payload,NSPasteboard.general.changeCount==expected else{failed=true;return}
      copied=payload.write(to:.general)
      failed = !copied
      DispatchQueue.main.asyncAfter(deadline:.now()+1.2){copied=false}
     }
    }label:{
      Label(copying ? "Preparing…" : (copied ? "Copied":"Copy"),systemImage:copied ? "checkmark":"doc.on.doc")
       .labelStyle(.titleAndIcon).font(.system(size:12,weight:.medium))
       .foregroundStyle(.white).padding(.horizontal,11).padding(.vertical,6)
       .background(.black.opacity(0.68),in:Capsule())
     }
     .disabled(copying).buttonStyle(.plain).keyboardShortcut("c",modifiers:.command).help("Copy image (⌘C)")
     .padding(.top,10+max(0,(height-w/ratio(clip))/2))
     .padding(.trailing,10+max(0,(w-height*ratio(clip))/2))
    }
  }.frame(width:w).background(.regularMaterial)
   .background(Button(""){dismiss()}.keyboardShortcut(.space,modifiers:[]).opacity(0))
 }
}
