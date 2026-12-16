import AppKit
import SwiftUI

func prepareOriginals(_ clips:[Clip]) async throws {
 try await Task.detached(priority:.userInitiated) {
  for c in clips {
   do{try Cloud.verify(c.file,c.id)}
   catch{throw LibraryError("Couldn’t prepare "+c.name+". Check the original or Dropbox and retry.")}
  }
 }.value
}

struct AgentBatch {
 let clips:[Clip]
 var count:Int{(clips.count+19)/20}
 func page(_ index:Int)->[Clip]{Array(clips.dropFirst(index*20).prefix(20))}
 func copyFiles(_ index:Int=0,to pb:NSPasteboard = .general,ifUnchanged expected:Int?=nil)->Bool{
  let files=page(index)
  guard !files.isEmpty,files.allSatisfy({FileManager.default.isReadableFile(atPath:$0.file.path)}),
        expected==nil || expected==pb.changeCount else{return false}
  pb.clearContents()
  return pb.writeObjects(page(index).map{$0.file as NSURL})
 }
}
final class AgentFlow:ObservableObject{
 @Published var busy=false
 var panel:NSPanel?
 static let shared=AgentFlow()
 func present(_ clips:[Clip],failure:@escaping(String)->Void){
  guard !busy else{return}
  guard let app=NSWorkspace.shared.urlForApplication(withBundleIdentifier:"ai.fal.agent") else{failure("Couldn’t find fal Agent on this Mac.");return}
  panel?.orderOut(nil)
  let change=NSPasteboard.general.changeCount
  guard !clips.isEmpty else{activate(app,nil,change,failure);return}
  let batch=AgentBatch(clips:clips)
  busy=true
  Task { @MainActor in
   do{
    try await prepareOriginals(clips)
    activate(app,batch,change,failure)
   }catch{busy=false;failure(error.localizedDescription)}
  }
 }
 func activate(_ app:URL,_ batch:AgentBatch?,_ change:Int,_ failure:@escaping(String)->Void){
  let config=NSWorkspace.OpenConfiguration()
  config.activates=true
  NSWorkspace.shared.openApplication(at:app,configuration:config){running,error in
   DispatchQueue.main.async{
    self.busy=false
    guard let running=running else{failure(error?.localizedDescription ?? "Couldn’t open fal Agent.");return}
    running.activate(options:[.activateAllWindows])
    if let b=batch{let copied=b.copyFiles(ifUnchanged:change);self.show(b,copied)}
   }
  }
 }
 func show(_ batch:AgentBatch,_ copied:Bool){
  panel?.orderOut(nil)
  let bounds=NSScreen.main?.visibleFrame ?? NSRect(x:0,y:0,width:1100,height:760)
  let p=NSPanel(contentRect:NSRect(x:bounds.maxX-328,y:bounds.maxY-252,width:304,height:202),styleMask:[.titled,.closable,.nonactivatingPanel,.fullSizeContentView],backing:.buffered,defer:false)
  p.titleVisibility = .hidden;p.titlebarAppearsTransparent=true
  p.isFloatingPanel=true;p.level = .floating;p.hidesOnDeactivate=false;p.isReleasedWhenClosed=false
  p.isMovableByWindowBackground=true;p.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary]
  p.contentView=NSHostingView(rootView:AgentTray(batch:batch,copied:copied))
  panel=p;p.orderFrontRegardless()
 }
}
struct AgentTray:View{
 let batch:AgentBatch
 let copied:Bool
 @LocalState var info=""
 @LocalState var index=0
 var current:[Clip]{batch.page(index)}
 var body:some View{
  VStack(spacing:10){
   HStack{
    if batch.count>1{Button{change(-1)}label:{Image(systemName:"chevron.left")}.disabled(index==0)}
    Text(batch.count>1 ? "Files \(index*20+1)–\(index*20+current.count) of \(batch.clips.count)" : "\(current.count) references").font(.headline)
    if batch.count>1{Button{change(1)}label:{Image(systemName:"chevron.right")}.disabled(index+1==batch.count)}
   }
   HStack(spacing:3){
    ForEach(current.prefix(5)){c in
     if let image=thumb(c){Image(nsImage:image).resizable().scaledToFill().frame(width:49,height:65).clipped().cornerRadius(5)}
    }
   }.frame(maxWidth:.infinity,minHeight:65).contentShape(Rectangle())
   .overlay{FileGrip(clips:current,click:{_ in copyFiles()},begin:{},end:{})}
   Text(info.isEmpty ? (copied ? "⌘V in the prompt or drag this stack":"Drag this stack into the prompt"):info).font(.caption).foregroundStyle(.secondary)
   HStack{
    Button("Copy files"){copyFiles()}
    Button("Done"){AgentFlow.shared.panel?.close()}
   }.controlSize(.small)
  }.padding(.horizontal,12).padding(.vertical,14).frame(width:304,height:200)
 }
 func change(_ delta:Int){
  let next=index+delta
  guard next>=0 && next<batch.count else{return}
  index=next
  info=batch.copyFiles(next) ? "Copied this batch · Paste in an empty prompt":"Drag this stack into the prompt"
 }
 func copyFiles(){
  info=batch.copyFiles(index) ? "Files copied · Paste in the prompt with ⌘V":"Drag the stack to attach"
 }
}
