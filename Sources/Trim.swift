import SwiftUI
import AVKit

enum Segment {
 static func export(_ source:URL,_ start:Double,_ end:Double)throws->URL {
  let dir=FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0].appendingPathComponent("Input Index/Clips")
  try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
  let name=String(source.deletingPathExtension().lastPathComponent.prefix(42))
  let output=dir.appendingPathComponent("\(name)-\(Int(start*1000))-\(Int(end*1000))-\(UUID().uuidString.prefix(6)).mp4")
  let p=Process()
  p.executableURL=Runtime.ffmpeg
  p.arguments=["-nostdin","-v","error","-ss",String(start),"-i",source.path,"-t",String(end-start),"-map","0:v:0","-map","0:a:0?","-vf","pad=ceil(iw/2)*2:ceil(ih/2)*2","-pix_fmt","yuv420p","-c:v","libx264","-preset","veryfast","-crf","17","-c:a","aac","-b:a","192k","-movflags","+faststart","-abort_on","empty_output",output.path]
  p.standardError=FileHandle.nullDevice
  try p.run();p.waitUntilExit()
  guard p.terminationStatus==0 else{
   try? FileManager.default.removeItem(at:output)
   throw NSError(domain:"Clippings",code:1,userInfo:[NSLocalizedDescriptionKey:"Couldn’t export this range. Try another selection."])
  }
  return output
 }
 static func copy(_ url:URL,to board:NSPasteboard)->Bool {
  board.clearContents()
  return board.writeObjects([url as NSURL])
 }
}
private struct Viewer:NSViewRepresentable {
 let player:AVPlayer
 func makeNSView(context:Context)->AVPlayerView{
  let v=AVPlayerView();v.controlsStyle = .none;v.player=player;return v
 }
 func updateNSView(_ view:AVPlayerView,context:Context){}
}
struct Trim:View {
 let clip:Clip
 var matchFrame:Int=0
 @Environment(\.dismiss) var dismiss
 @LocalState private var player=AVPlayer()
 @LocalState private var duration=0.0
 @LocalState private var a=0.0
 @LocalState private var b=0.0
 @LocalState private var position=0.0
 @LocalState private var busy=false
 @LocalState private var playing=false
 @LocalState private var message=""
 @LocalState private var result:URL?
 @LocalState private var handle=0
 @LocalState private var frames=[NSImage]()
 private func clock(_ t:Double)->String{String(format:"%02d:%02d.%02d",Int(t)/60,Int(t)%60,Int(t*100)%100)}
 private func time(_ t:Double)->CMTime{CMTime(seconds:t,preferredTimescale:600)}
 private func seek(_ t:Double){
  playing=false;player.pause();position=max(0,min(t,duration))
  player.seek(to:time(position),toleranceBefore:.zero,toleranceAfter:.zero)
 }
 private func play(){
  if playing{seek(player.currentTime().seconds);return}
  player.currentItem?.forwardPlaybackEndTime=time(b)
  if position<a || position>=b-0.03{seek(a)}
  playing=true;player.play()
 }
 private func mark(_ first:Bool,_ t:Double){
  if first{a=min(max(0,t),b-0.1)}else{b=max(a+0.1,min(t,duration))}
  message="";result=nil
  player.currentItem?.forwardPlaybackEndTime = .invalid
  seek(first ? a:max(a,b-0.04))
 }
 private func export(){
  player.pause();playing=false;busy=true;message="Preparing MP4…"
  let start=a,end=b,url=clip.file
  Task{
   defer{busy=false}
   do{
    let file=try await Task.detached(priority:.userInitiated){try Segment.export(url,start,end)}.value
    result=file
    message=Segment.copy(file,to:.general) ? "Copied · Paste with ⌘V":"Copy failed · Drag the file from Finder"
   }catch{message=error.localizedDescription}
  }
 }
 private var timeline:some View{
  GeometryReader{g in
   let w=g.size.width,l=w*a/duration,r=w*b/duration
   ZStack(alignment:.leading){
    HStack(spacing:0){
     ForEach(frames.indices,id:\.self){i in
      Image(nsImage:frames[i]).resizable().scaledToFill().frame(width:w/12,height:54).clipped()
     }
    }.frame(width:w,height:54,alignment:.leading).background(.black)
    Color.black.opacity(0.65).frame(width:l)
    Color.black.opacity(0.65).frame(width:max(0,w-r)).offset(x:r)
    RoundedRectangle(cornerRadius:4).strokeBorder(.indigo,lineWidth:3).frame(width:max(0,r-l)).offset(x:l)
    ForEach([l,r],id:\.self){x in
     RoundedRectangle(cornerRadius:4).fill(.indigo).frame(width:12).overlay{Capsule().fill(.white).frame(width:2,height:20)}.offset(x:x-6)
    }
    Color.white.frame(width:2).shadow(radius:2).offset(x:w*position/duration-1)
   }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged{v in
    let x=v.startLocation.x
    if handle==0{handle=min(abs(x-l),abs(x-r))>10 ? 3:abs(x-l)<abs(x-r) ? 1:2}
    let t=v.location.x/w*duration
    if handle==3{player.currentItem?.forwardPlaybackEndTime = .invalid;seek(t)}else{mark(handle==1,t)}
   }.onEnded{_ in handle=0})
  }.frame(height:54).padding(.horizontal,6).help("Drag the ends to trim or click to seek")
 }
 var body:some View{
  VStack(spacing:14){
   HStack{Text(clip.name).lineLimit(1).truncationMode(.middle);Spacer();Button("Done"){dismiss()}.keyboardShortcut(.cancelAction)}
   Viewer(player:player).frame(height:340).background(.black).clipShape(RoundedRectangle(cornerRadius:8)).onTapGesture{play()}
   if duration>0{
    timeline
    HStack{
     Button{play()}label:{Image(systemName:playing ? "pause.fill":"play.fill")}.keyboardShortcut(.space,modifiers:[])
     Text(clock(position)).foregroundStyle(.secondary)
     Spacer()
     Button("In  "+clock(a)){mark(true,position)}.keyboardShortcut("i",modifiers:[])
     Button("Out  "+clock(b)){mark(false,position)}.keyboardShortcut("o",modifiers:[])
     Button("Reset"){a=0;mark(false,duration);seek(0)}
    }.monospacedDigit()
   }
   HStack{
    Text(message.isEmpty ? "Drag the ends or press I and O" : message).foregroundStyle(.secondary)
    if let file=result{Button("Show in Finder"){NSWorkspace.shared.activateFileViewerSelecting([file])}}
    Spacer()
    if busy{ProgressView().controlSize(.small)}
    Button("Copy clip · "+clock(b-a)){export()}.buttonStyle(.borderedProminent).keyboardShortcut("c",modifiers:.command).disabled(duration==0)
   }
  }.padding(20).frame(width:720).disabled(busy).interactiveDismissDisabled(busy)
  .onDisappear{player.pause()}
  .onReceive(Timer.publish(every:0.04,on:.main,in:.common).autoconnect()){_ in
   guard playing else{return}
   let t=player.currentTime().seconds
   if t.isFinite{position=t}
   if t>=b || player.timeControlStatus == .paused{playing=false}
  }
  .task{
   let asset=AVURLAsset(url:clip.file)
   guard let d=try? await asset.load(.duration).seconds,d.isFinite,d>=0.1,(try? await asset.load(.isPlayable))==true else{message="This video can’t be previewed on this Mac.";return}
   player.replaceCurrentItem(with:AVPlayerItem(asset:asset))
   b=d;duration=d
   if matchFrame>0{seek(d*Double(matchFrame)/6)}
   let gen=AVAssetImageGenerator(asset:asset)
   gen.appliesPreferredTrackTransform=true;gen.maximumSize=CGSize(width:220,height:150)
   for i in 0..<12{
    if Task.isCancelled{return}
    if let image=try? await gen.image(at:time((Double(i)+0.5)*d/12)).image{frames.append(NSImage(cgImage:image,size:.zero))}
   }
  }
 }
}
