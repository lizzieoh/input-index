import SwiftUI
import UniformTypeIdentifiers
import Combine
import WebKit
import QuickLookUI
import QuickLook

class Library:ObservableObject {
 let catalog=Catalog()
 @Published var clips=[Clip]()
 @Published var recoveryError:String?
 @Published var removing=false
 var afterRemoval=[()->Void]()
 var importing=false
 @Published var failedImports=0
 @Published var lastImport=""
 var importedToCanvas:((Clip)->Void)?
 var lastQueueError=""
 @Published var savePath=UserDefaults.standard.string(forKey:"originalsFolder") ?? "" {
  didSet{UserDefaults.standard.set(savePath,forKey:"originalsFolder")}
 }
 var destinationURL:URL {savePath.isEmpty ? (Cloud.enabled ? Cloud.folder:root) : URL(fileURLWithPath:savePath,isDirectory:true)}
 func chooseFolder(){
  let picker=NSOpenPanel()
  picker.canChooseDirectories=true
  picker.canChooseFiles=false
  picker.canCreateDirectories=true
  picker.allowsMultipleSelection=false
  picker.directoryURL=destinationURL
  picker.prompt="Save Here"
  picker.message="Choose where to save new originals. Existing files stay in place."
  guard picker.runModal() == .OK,let url=picker.url?.resolvingSymlinksInPath() else{return}
  guard FileManager.default.isWritableFile(atPath:url.path) else{
   let alert=NSAlert()
   alert.messageText="Choose a writable folder."
   alert.runModal()
   return
  }
  savePath=url.path == (Cloud.enabled ? Cloud.folder:root).path ? "" : url.path
  status="Saving to "+destinationURL.lastPathComponent
 }
 @Published var jobs=0
 @Published var status="Ready"
 @Published var errors=[String]()
 let queue=DispatchQueue(label:"downloads")
 let web=WKWebView()
 @Published var location=""
 init(){ loadCatalog();web.publisher(for: \.url).map{$0?.absoluteString ?? ""}.receive(on:DispatchQueue.main).assign(to:&$location) }
 let tagging=DispatchQueue(label:"vision",qos:.utility)
 var prints=[String:PrintKey]()
 var preparingPrints=false
 var fingerprintRevision=0
 let storageQueue=DispatchQueue(label:"cloud",qos:.utility)
 @Published var cloudStatus="Dropbox"
 @Published var syncing=false
 var started=false
 let references=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures/fal Agent References")
 let outbox=support.appendingPathComponent("Figma")
 var server:Process?
 @Published var code=""

 @Published var autoFigma=false
 func start(){
  guard !started,recoveryError==nil else{return}
  started=true
  prepareFingerprints()
  syncCloud()
  for c in clips where c.analysis==nil{tag(c)}
 }
 func tag(_ clip:Clip){
  tagging.async{
   do{
    let result=try analyze(root.appendingPathComponent(".thumbs/"+clip.id+".jpg"))
    DispatchQueue.main.async{
     self.whenStable{
      guard self.recoveryError==nil,let i=self.clips.firstIndex(where:{$0.id==clip.id}) else{return}
      self.clips[i].analysis=result
      self.persist()
     }
    }
   }catch{DispatchQueue.main.async{self.errors.append(clip.name+" • "+error.localizedDescription)}}
  }
 }
 func pair(){
  if server?.isRunning != true {
   do{
    try FileManager.default.createDirectory(at:outbox,withIntermediateDirectories:true)
    let proc=Process(),pipe=Pipe()
    proc.executableURL=Runtime.python
    proc.arguments=["-I","-B",Bundle.main.path(forResource:"figma",ofType:"py")!]
    proc.standardInput=pipe;proc.currentDirectoryURL=outbox
    code=UUID().uuidString
    try proc.run()
    pipe.fileHandleForWriting.write(Data((code+"\n").utf8))
    pipe.fileHandleForWriting.closeFile()
    server=proc
   }catch{errors.append(error.localizedDescription);return}
  }
  NSPasteboard.general.clearContents();NSPasteboard.general.setString(code,forType:.string)
  status="Code copied • Paste in the Input Index Figma plugin"
 }
}
struct Browser:NSViewRepresentable {
 let web:WKWebView
 func makeNSView(context:Context)->WKWebView{web}
 func updateNSView(_ view:WKWebView,context:Context){}
}
let scanScript = (try! String(contentsOf:Bundle.main.url(forResource:"scan",withExtension:"js")!,encoding:.utf8)) + "\ncollect()"
typealias LocalState<T> = SwiftUI.State<T>
struct Positions:PreferenceKey {
 static var defaultValue:[String:CGRect]=[:]
 static func reduce(value:inout [String:CGRect],nextValue:()->[String:CGRect]){value.merge(nextValue()){_,last in last}}
}
let cache=NSCache<NSString,NSImage>()
func thumb(_ c:Clip,frame:Int=0)->NSImage?{
 if frame>0{
  let key=c.id+".\(frame)"
  if let image=cache.object(forKey:key as NSString){return image}
  if let image=NSImage(contentsOf:root.appendingPathComponent(".thumbs/"+key+".jpg")){
   cache.setObject(image,forKey:key as NSString);return image
  }
 }
 if let v=cache.object(forKey:c.id as NSString){return v}
 guard let img=NSImage(contentsOf:root.appendingPathComponent(".thumbs/"+c.id+".jpg")) else{return nil}
 cache.countLimit=160;cache.setObject(img,forKey:c.id as NSString);return img
}
func ratio(_ c:Clip)->CGFloat{
 let d=c.size.components(separatedBy:" × ").compactMap{Double($0)}
 return d.count==2 ? min(3,max(0.32,d[0]/max(1,d[1]))) : 1
}
struct Line:Identifiable{
 let items:[Clip],height:CGFloat
 var id:String{items[0].id}
}
func rows(_ clips:[Clip],_ available:CGFloat,_ target:CGFloat,gutter:CGFloat)->[Line]{
 var list=[Line](),line=[Clip](),sum:CGFloat=0
 for c in clips{
  sum+=ratio(c);line.append(c)
  let h=max(1,(available-CGFloat(line.count-1)*gutter)/sum)
  if h<=target*1.12{list.append(Line(items:line,height:h));sum=0;line=[]}
 }
 if !line.isEmpty{list.append(Line(items:line,height:target))}
 return list
}
struct Home:View {
 @StateObject var lib=Library()
 @StateObject var board=ReferenceBoard()
 @LocalState private var canvasTarget=false
 @AppStorage("canvasPanelWidth") private var panelWidth = 0.0
 @LocalState private var resizingFrom: CGFloat?
 @LocalState private var proposedWidth: CGFloat?
 @LocalState private var dividerHover = false
 @AppStorage("savedVisualQueries") var bookmarkData=Data()
 @StateObject var visual=VisualSearch()
 @ObservedObject var agent=AgentFlow.shared
 @LocalState var address=""
 @LocalState var query=""
 @LocalState var section="Library"
 @LocalState var ref=""
 @LocalState var entries=[[String:Any]]()
 @LocalState var found=[String]()
 @LocalState var chosen=Set<String>()
 @LocalState var picker=false
 @LocalState var log=false
 @LocalState var preview:Clip?
 @LocalState var trimming:Clip?
 func openPreview(_ c:Clip){
  if c.video{trimming=c}else{preview=c}
 }
 @AppStorage("thumbnailHeight") private var thumbnailHeight=205.0
 @AppStorage("thumbnailGutter") private var gutter=2.0
 let sections=["Library","Images","Videos","Favorites","Browser"]
 let icons=["square.grid.2x2","photo","film","star","globe"]
 var urls:[String]{address.split(whereSeparator:{$0.isWhitespace}).map{String($0)}.map{$0.contains("://") ? $0 : "https://"+$0}.filter{["http","https"].contains(URL(string:$0)?.scheme ?? "")}}
 func searchText(_ c:Clip)->String{[c.name,c.tags,c.source,c.notes ?? "",c.analysis?.words.joined(separator:" ") ?? "",c.analysis?.colors.joined(separator:" ") ?? ""].joined(separator:" ")}
 func findVisuals(){
  let (text,types)=SearchIntent.parse(query)
  let eligible=lib.clips.filter{c in
   let included=section=="Library" || section=="Images" && !c.video || section=="Videos" && c.video || section=="Favorites" && c.star
   return included && SearchIntent.matches((c.name as NSString).pathExtension.lowercased(),video:c.video,types:types)
  }
  visual.find(text,eligible.map(\.id))
 }
 var filtered:[Clip]{
 if query.hasPrefix("oldest:"),let count=Int(query.dropFirst(7)),count>0,section=="Library"{return Array(lib.clips.suffix(count))}
 let scope=lib.clips.filter{c in
  section=="Library" || section=="Images" && !c.video || section=="Videos" && c.video || section=="Favorites" && c.star
 }
 let (q,types)=SearchIntent.parse(query)
 let candidates=scope.filter{types.isEmpty || SearchIntent.matches(($0.name as NSString).pathExtension.lowercased(),video:$0.video,types:types)}
 if q.isEmpty{return candidates}
 let parts=q.split(whereSeparator:{$0.isWhitespace}).map(String.init)
 var hits=[(Clip,Double)]()
 for c in candidates{
  let text=searchText(c).lowercased()
  let exact=text.contains(q)
  let all=exact || parts.allSatisfy{text.contains($0)}
  guard all || visual.scores[c.id] != nil else{continue}
  let manual=[c.tags,c.notes ?? ""].joined(separator:" ").lowercased().contains(q)
  let weight:Double=manual ? 1:(exact ? 0.04:(all ? 0.02:0))
  hits.append((c,weight+(visual.scores[c.id] ?? 0)))
 }
 return hits.sorted{$0.1>$1.1}.map{$0.0}
 }
 func browse(){
 guard let s=urls.first,let url=URL(string:s) else{return}
 section="Browser";found=[];lib.web.load(URLRequest(url:url))
 }
 func scan(){
 let page=lib.web.url?.absoluteString ?? ""
 lib.web.evaluateJavaScript(scanScript,in:nil,in:.defaultClient){result in
 guard case let .success(value)=result else {if case let .failure(err)=result{lib.errors.append(err.localizedDescription);log=true};return}
 ref=page;entries=value as? [[String:Any]] ?? [];found=entries.compactMap{$0["preview"] as? String};chosen=Set(entries.filter{($0["skip"] as? String ?? "").isEmpty}.compactMap{$0["preview"] as? String});picker=true
 }
 }
 @LocalState var dragging=[Clip]()
 @LocalState var falOver=false
 @LocalState var hoverTask:DispatchWorkItem?
 @LocalState var revealed=false
 @LocalState var figOver=false
 @LocalState var sidebar=true
 @LocalState var picked=Set<String>()
 @LocalState var anchor:String?
 @LocalState var hovered:String?
 @LocalState var inspector:Clip?
 @LocalState var panel=""
 @LocalState var frames=[String:CGRect]()
 @LocalState var baseline:Set<String>?
 @LocalState var batchTag=""
 @LocalState var tagging=false
 @LocalState var brush=true
 @FocusState var gridFocused:Bool
 @FocusState var searchFocused:Bool
 func closeSearch(){query="";panel="";gridFocused=true}
 var selected:[Clip]{filtered.filter{picked.contains($0.id)}}
 func clear(){picked=[];anchor=nil;baseline=nil}
 func choose(_ c:Clip){
  gridFocused=true
  let ids=filtered.map(\.id)
  if NSEvent.modifierFlags.contains(.shift),let a=anchor,let i=ids.firstIndex(of:a),let j=ids.firstIndex(of:c.id){
   picked.formUnion(ids[min(i,j)...max(i,j)])
  }else{
   if !picked.insert(c.id).inserted{picked.remove(c.id)}
   anchor=c.id
  }
 }
 func toggleStar(_ list:[Clip]){
  let ids=Set(list.map(\.id)),flag=list.contains{!$0.star}
  for i in lib.clips.indices where ids.contains(lib.clips[i].id){lib.clips[i].star=flag}
  lib.persist()
 }
 func selectAll(){picked=Set(filtered.map(\.id));anchor=filtered.first?.id;gridFocused=true}
 private func gridSlider(_ name:String,icon:String,value:Binding<Double>,range:ClosedRange<Double>,reset:Double)->some View{
  HStack(spacing:5){
   Button{value.wrappedValue=reset}label:{
    Image(systemName:icon).font(.system(size:12)).frame(width:18,height:22).contentShape(Rectangle())
   }.accessibilityLabel("Reset \(name)").help("Reset \(name.lowercased())")
   Slider(value:Binding(get:{value.wrappedValue},set:{value.wrappedValue=$0.rounded()}),in:range){Text(name)}
    .labelsHidden().controlSize(.small).tint(.secondary)
    .frame(minWidth:58,idealWidth:82,maxWidth:82)
    .accessibilityValue("\(Int(value.wrappedValue)) points")
    .help("\(name) · \(Int(value.wrappedValue)) pt")
  }
 }
 func reconcileBoard(){
  let available=Set(lib.clips.map(\.id))
  var mapping=[String:String]()
  for clip in lib.clips{
   for id in clip.replaces ?? [] where !available.contains(id){mapping[id]=clip.id}
  }
  board.reconcile(available,replacements:mapping)
  if !mapping.isEmpty{picked=Set(picked.map{mapping[$0] ?? $0})}
 }
 func collectSelection(){
  guard !picked.isEmpty else{return}
  board.collect(selected)
  clear()
 }
 @LocalState private var copying=false
 private var canCopy:Bool{!copying && (!picked.isEmpty || !board.layout.pieces.isEmpty)}
 private func copyReferences(){
  guard canCopy else{return}
  let count=picked.count
  let action:ReferenceCopy
  if count==0{
   action = .canvas(board.layout,lib.clips)
  }else{
   let clips=selected
   guard clips.count==count else{feedback("Selection changed. Copy again.");return}
   action = .originals(clips)
  }
  let change=NSPasteboard.general.changeCount
  copying=true
  Task { @MainActor in
   defer{copying=false}
   do{
    try await action.write(to:.general,ifUnchanged:change)
    feedback(count==0 ? "Canvas copied":(count==1 ? "Copied":"Copied \(count) files"))
   }catch{feedback(error.localizedDescription)}
  }
 }
 private var copyButton:some View{
  let title=picked.isEmpty ? "Copy canvas as PNG":"Copy selection"
  return Button(action:copyReferences){
   ZStack{
    if copying{ProgressView().controlSize(.small)}
    else{Image(systemName:"doc.on.doc").frame(width:20,height:20)}
   }.frame(width:36,height:36).contentShape(Rectangle())
  }.disabled(!canCopy).accessibilityLabel(Text(copying ? "Copying":title)).help(Text(title))
 }
 @LocalState private var gridRevealID:String?
 private func showOriginal(_ id:String){
  guard lib.clips.contains(where:{$0.id == id}) else{feedback("Original missing from library");return}
  if !filtered.contains(where:{$0.id == id}) {
   section="Library"
   query=""
  }
  panel=""
  searchFocused=false
  gridRevealID=id
 }
 private var canvasToggle:some View{
  Button{board.isOpen=true}label:{
   HStack(spacing:5) {
    Image(systemName:"sidebar.right")
    if !board.layout.pieces.isEmpty {
     Text("Canvas").font(.system(size:12,weight:.medium))
     Text(String(board.layout.pieces.count)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
    }
   }.foregroundStyle(canvasTarget ? Color.blue:Color.primary)
    .frame(height:26).contentShape(Rectangle())
  }.accessibilityLabel("Open canvas").help("Open canvas or drop references here")
   .onDrop(of:[UTType.fileURL],isTargeted:$canvasTarget){providers in
    guard !dragging.isEmpty else{return lib.dropFiles(providers,canvas:true)}
    board.collect(dragging)
    return true
   }
 }
 private var searching: Bool { panel=="search" || !query.isEmpty }
 @ViewBuilder private var gridSliders:some View{
    gridSlider("Thumbnail size",icon:"photo",value:$thumbnailHeight,range:85...480,reset:205)
    gridSlider("Gutter",icon:"arrow.left.and.right",value:$gutter,range:0...32,reset:2)
 }
 private func controls(_ available: CGFloat)->some View{
  let narrow = available < 530
  let hideSliders = available < (searching ? 720:510)
  return HStack(spacing:narrow ? 8:12){
   Button{sidebar.toggle()}label:{Image(systemName:"sidebar.left")}.help("Toggle sidebar").keyboardShortcut("s",modifiers:[.command,.control])
   if !sidebar && (!narrow || !searching){Menu{
    ForEach(0..<5){i in Button{section=sections[i]}label:{Label(sections[i],systemImage:icons[i])}}
    Divider()
   Button("Select all"){selectAll()}
    Button("Show in Finder"){NSWorkspace.shared.open(lib.destinationURL)}
   }label:{Text(section).font(.headline)}.menuStyle(.borderlessButton).fixedSize()}
   if section != "Browser" {
    Spacer(minLength:0)
    if lib.jobs>0 && (!narrow || !searching){ProgressView().controlSize(.small);Text("\(lib.jobs)")}
    if !lib.errors.isEmpty || lib.failedImports>0{Button{log=true}label:{Image(systemName:"exclamationmark.circle")}.help("Import activity and retry")}
    if !hideSliders { gridSliders }
    if searching{
     HStack(spacing:7){
      if visual.busy || (visual.indexing && query.isEmpty){ProgressView().controlSize(.small).help(visual.indexing ? "Indexing visuals":"Searching visuals")}
      else{Image(systemName:"magnifyingglass").foregroundStyle(.secondary)}
      TextField(visual.unavailable ? "Search text only":"Search by idea, color or tag",text:$query)
       .textFieldStyle(.plain).focused($searchFocused)
       .onAppear{DispatchQueue.main.async{searchFocused=true}}
       .onExitCommand{closeSearch()}
      if !narrow && !query.isEmpty && !visual.busy{Text(String(filtered.count)).font(.caption).foregroundStyle(.secondary).help(visual.keywords.isEmpty ? "Matches":visual.keywords)}
      if !query.isEmpty{
       Button{toggleSaved()}label:{Image(systemName:currentBookmark==nil ? "bookmark":"bookmark.fill")}.help(currentBookmark==nil ? "Save search to sidebar":"Unsave search")
      }
      Button{closeSearch()}label:{Image(systemName:"xmark.circle.fill")}.help("Close search")
     }.frame(minWidth:130,idealWidth:270,maxWidth:270).padding(.vertical,5).padding(.leading,8).padding(.trailing,4)
      .background(.primary.opacity(0.06),in:Rectangle())
    }else{
     Button{gridFocused=false;panel="search"}label:{Image(systemName:"magnifyingglass")}.help("Search").keyboardShortcut("f",modifiers:.command)
    }
    if !narrow || !searching { Button{panel=panel=="import" ? "":"import"}label:{Image(systemName:"plus")}.help("Add links or scan a page") }
    HStack(spacing:4){
     Button{panel="settings"}label:{Image(systemName:"slider.horizontal.3")}.help("View and destinations")
     .popover(isPresented:Binding(get:{panel=="settings"},set:{if !$0{panel=""}})){
      VStack(alignment:.leading,spacing:0){
       if hideSliders{HStack(spacing:14){gridSliders}.buttonStyle(.plain).padding([.top,.horizontal],18)}
       settings
      }
     }
     copyButton
     if !board.isOpen{canvasToggle}
    }
   }else{
    Spacer()
    Button("Back"){lib.web.goBack()}
    Button("Save page video"){if let u=lib.web.url{lib.save([u.absoluteString])}}
    Button("Scan page"){scan()}
    Button("Done"){section="Library";panel=""}
   }
  }.buttonStyle(.plain).padding(.horizontal,narrow ? 9:15).frame(height:38)
 }
 var settings:some View{
  VStack(alignment:.leading,spacing:12){
    HStack{
    Text("Save new originals to").font(.headline)
    Spacer()
    Button("Choose…"){panel="";DispatchQueue.main.async{lib.chooseFolder()}}
   }
   Text(lib.destinationURL.path).font(.caption).lineLimit(2).truncationMode(.middle).help(lib.destinationURL.path)
   if !lib.savePath.isEmpty{Button(Cloud.enabled ? "Reset to Dropbox":"Reset to Pictures"){lib.savePath=""}}
   Divider()
   Button("Import activity"){panel="";log=true}
   Button("Select all"){selectAll();panel=""}
   Button("Add browser bookmark…"){Runtime.bookmark()}
   Button("Connect Chrome extension"){
    do{try Runtime.connect();panel="";feedback("Chrome bridge connected")}
    catch{lib.errors.append(error.localizedDescription);log=true}
   }
   Button("Reset thumbnail size and gutter"){thumbnailHeight=205;gutter=2}
   Divider()
   if Cloud.enabled{
    Button{NSWorkspace.shared.open(Cloud.folder)}label:{Label("Dropbox originals",systemImage:"cloud")}
    Text(lib.syncing ? "Checking Dropbox…":lib.cloudStatus).font(.caption)
    Text("Cached originals are released after a day of inactivity. Right-click to keep offline.").font(.caption).foregroundStyle(.secondary)
    Button("Check sync now"){lib.syncCloud()}.disabled(lib.syncing)
    Divider()
   }
    Text("Destinations").font(.headline)
 Button("Open local archive"){try? FileManager.default.createDirectory(at:lib.references,withIntermediateDirectories:true);NSWorkspace.shared.open(lib.references)}
 Divider()
 Toggle("Queue for Figma",isOn:$lib.autoFigma)
 Button("Copy pairing code"){lib.pair()}
 Button("Figma plugin…"){NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.resourceURL!.appendingPathComponent("Figma/manifest.json")])}
 Text("Queue applies to new saves. Right-click a thumbnail for more options.").font(.caption).foregroundStyle(.secondary)

   Divider()
   Text("Click to toggle · Shift-click a range\nDrag from an unselected image to select · ⌘A selects all\nDrag selected images to fal Agent\nDelete removes selection · Space previews · Esc clears").font(.caption).foregroundStyle(.secondary)
   Text(lib.status).font(.caption).lineLimit(2)
  }.padding(18).frame(width:270)
 }
 func transfer(_ list:[Clip],_ fal:Bool){
  if fal{
   agent.present(list){message in lib.errors.append(message);feedback(message)}
   return
  }
  guard !list.isEmpty else{return}
  let old=lib.errors.count
  for c in list{lib.send(c)}
  feedback("Queued \(list.count-(lib.errors.count-old)) for Figma")
 }
 private func sidebarDestination(_ fal:Bool)->some View {
  let name = fal ? "fal Agent" : "Figma"
  let over = fal ? falOver : figOver
  return Button {
   if !fal && picked.isEmpty { panel="settings" }
   else { transfer(selected,fal) }
  } label: {
   ZStack {
    if fal && agent.busy { ProgressView().controlSize(.small) }
    else { destinationLogo(fal) }
   }
   .frame(width:42,height:42).contentShape(Rectangle())
   .background(Color.indigo.opacity(over ? 0.55 : dragging.isEmpty ? 0 : 0.16),in:Rectangle())
  }
  .accessibilityLabel(Text(name)).help(Text(name))
  .onDrop(of:[UTType.fileURL],isTargeted:fal ? $falOver:$figOver){_ in
   guard !dragging.isEmpty else{return false}
   transfer(dragging,fal)
   return true
  }
 }
 private func destinationLogo(_ fal:Bool)->some View {
  Image(nsImage: fal ? DestinationIcons.agent : DestinationIcons.figma)
   .renderingMode(.original).resizable().scaledToFit()
   .frame(width:26,height:26).accessibilityHidden(true)
 }
 func destination(_ fal:Bool)->some View{
  let over=fal ? falOver:figOver
  return Button{transfer(selected,fal)}label:{
   HStack(spacing:6){destinationLogo(fal);Text(fal ? "fal Agent":"Figma")}.fontWeight(.medium).padding(.horizontal,10).frame(height:34)
    .background(over ? Color.indigo : dragging.isEmpty ? Color.clear : Color.indigo.opacity(0.18),in:Rectangle())
    .foregroundStyle(over ? Color.white:Color.primary).contentShape(Rectangle())
  }.onDrop(of:[UTType.fileURL],isTargeted:fal ? $falOver:$figOver){_ in
   guard !dragging.isEmpty else{return false}
   transfer(dragging,fal);return true
  }.help(fal ? "Open selection with fal Agent":"Drop or click to queue in Figma")
 }
 func grip(_ c:Clip,_ group:[Clip])->some View{
  FileGrip(clips:group,click:{count in if count==2{openPreview(c)}else{choose(c)}},begin:{revealed=false;dragging=group},end:{hoverTask?.cancel();dragging=[];falOver=false;figOver=false})
 }
 func confirmRemoval(_ batch:[Clip]){
  guard !batch.isEmpty else{return}
  let label=batch.count==1 ? "1 item":"\(batch.count) items"
  let alert=NSAlert()
  alert.messageText="Remove \(label) from Input Index?"
  alert.informativeText="Move originals to Trash (also removes synced files from Dropbox), or keep the files. Both options remove their tags, notes and pending Figma entries."
  alert.addButton(withTitle:"Cancel").keyEquivalent="\u{1b}"
  alert.addButton(withTitle:"Move to Trash").hasDestructiveAction=true
  alert.addButton(withTitle:"Remove from Library Only")
  let choice=alert.runModal()
  guard choice == .alertSecondButtonReturn || choice == .alertThirdButtonReturn else{return}
  let trash=choice == .alertSecondButtonReturn
  let before=lib.errors.count
  lib.remove(batch,trash:trash){removed in
  picked.subtract(removed)
  anchor=nil;baseline=nil
  if let c=inspector,removed.contains(c.id){inspector=nil}
  if lib.errors.count>before{
   let warning=NSAlert()
   warning.messageText="Removed \(removed.count) of \(batch.count) items"
   warning.informativeText=lib.errors[before...].prefix(3).joined(separator:"\n")
   warning.runModal()
  }else{feedback(trash ? "Moved \(label) to Trash":"Removed \(label) · Files kept")}
  }
 }
 var actions:some View{
  HStack(spacing:14){
   Button{clear()}label:{Image(systemName:"xmark")}.help("Clear selection")
   HStack(spacing:4){Image(systemName:"circle.grid.2x2.fill");Text("\(dragging.isEmpty ? picked.count:dragging.count)").monospacedDigit().bold()}.overlay{if let first=selected.first{grip(first,selected)}}.help("Drag selected originals to fal Agent")
   if selected.count==1,let c=selected.first,c.video{Button("Trim"){trimming=c}}
   Button("All"){selectAll()}
   Button("Collect"){collectSelection()}.help("Add selection to canvas · C")
   Divider().frame(height:16)
   Button{toggleStar(selected)}label:{Image(systemName:selected.allSatisfy{$0.star} ? "star.fill":"star")}.help("Toggle favorites")
   Button{tagging=true}label:{Image(systemName:"tag")}.help("Add tags").popover(isPresented:$tagging){
    HStack{TextField("Add tags",text:$batchTag);Button("Apply"){
     let tag=batchTag.trimmingCharacters(in:.whitespacesAndNewlines)
     for i in lib.clips.indices where picked.contains(lib.clips[i].id){
      let old=lib.clips[i].tags
      if !tag.isEmpty && !old.components(separatedBy:", ").contains(tag){lib.clips[i].tags=old.isEmpty ? tag:old+", "+tag}
     }
     lib.persist();batchTag="";tagging=false
    }.keyboardShortcut(.defaultAction)}.padding().frame(width:285)
   }
   if !sidebar{destination(true);destination(false)}
   Button{confirmRemoval(selected)}label:{Image(systemName:"trash")}.help("Remove selected items · Delete").accessibilityLabel("Remove selected items")
   Button{NSWorkspace.shared.activateFileViewerSelecting(selected.map(\.file))}label:{Image(systemName:"folder")}.help("Reveal selection in Finder")
  }.buttonStyle(.plain).padding(.horizontal,18).frame(height:42).background(Color(nsColor:.windowBackgroundColor)).overlay{Rectangle().strokeBorder(.primary.opacity(0.25))}
 }
 @LocalState var toast=""
 func feedback(_ s:String){toast=s;DispatchQueue.main.asyncAfter(deadline:.now()+2){if toast==s{toast=""}}}
 var rail:some View{
  VStack(alignment:.leading,spacing:4){
   Text("Input Index").font(.system(size:19,weight:.bold)).tracking(-0.9).padding(.leading,8).frame(height:38).padding(.bottom,10)
   ForEach(0..<5){i in
    Button{section=sections[i];query="";clear()}label:{
     HStack {
      Text(sections[i]).font(.system(size:14,weight:.medium)).tracking(-0.35)
      Spacer()
      if section==sections[i]{Circle().frame(width:6,height:6)}
     }
     .foregroundStyle(section==sections[i] ? Color.primary : Color.primary.opacity(0.68))
     .padding(.horizontal,8).frame(height:26).contentShape(Rectangle())
     .accessibilityAddTraits(section==sections[i] ? .isSelected : [])

    }
   }
   if !saved.isEmpty{savedTags}else{Spacer()}
   HStack(spacing:4){
    sidebarDestination(true)
    sidebarDestination(false)
    Spacer(minLength:0)
   }
  }.buttonStyle(.plain).padding(.horizontal,9).padding(.bottom,12).frame(width:148)
 }
 @ViewBuilder private var libraryContent:some View{
  if filtered.isEmpty{
   VStack(spacing:8){
    Spacer()
    if lib.clips.isEmpty {
     Text("Start a collection").font(.system(size:20,weight:.semibold))
     Text("Drop files here or paste a link above.").foregroundStyle(.secondary)
     Button("Add browser bookmark…"){Runtime.bookmark()}.buttonStyle(.link)
     Button("Choose save folder…"){lib.chooseFolder()}.buttonStyle(.link).help(lib.destinationURL.path)
     Text(lib.destinationURL.path).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
    }else{Text(visual.busy ? "Searching visuals…":"No matches").foregroundStyle(.secondary)}
    Spacer()
   }.frame(maxWidth:.infinity)
  }else{gallery}
 }
 private func panelDivider(_ width:CGFloat,limit:CGFloat)->some View {
  ZStack {
   Rectangle().fill(Color.primary.opacity(dividerHover ? 0.32:0.12)).frame(width:1)
   Capsule().fill(Color.primary.opacity(dividerHover ? 0.65:0.3)).frame(width:3,height:34)
  }.frame(width:9).contentShape(Rectangle())
   .onHover{inside in
    if inside != dividerHover {
     dividerHover=inside
     if inside{NSCursor.resizeLeftRight.push()}else{NSCursor.pop()}
    }
   }
   .onDisappear{if dividerHover{NSCursor.pop();dividerHover=false}}
   .gesture(DragGesture(minimumDistance:2,coordinateSpace:.global).onChanged{move in
    if resizingFrom==nil{resizingFrom=width}
    proposedWidth=min(limit,(resizingFrom ?? width)-move.translation.width)
   }.onEnded{_ in
    if let proposedWidth {
     if proposedWidth<210{board.close()}
     else{panelWidth=max(300,proposedWidth);board.expanded=false}
    }
    resizingFrom=nil;proposedWidth=nil
   })
   .onTapGesture(count:2){board.close()}
   .help("Drag to resize · Double-click to collapse")
 }
 private func library(_ available:CGFloat)->some View{
  VStack(spacing:0){
   controls(available)
   if !Runtime.ready { Text("Import tools missing. Reinstall Input Index from the Mac download.").font(.callout).padding(8) }
  if panel=="import" || section=="Browser" || lib.clips.isEmpty{
    HStack{
     TextField("Paste image, video or page links",text:$address).textFieldStyle(.roundedBorder).onSubmit{browse()}
     Button("Files…"){lib.chooseFiles()}.help("Import photos or videos from Finder")
     Button("Browse"){browse()}.disabled(urls.isEmpty)
     Button("Download"){lib.save(urls);address="";panel=""}.buttonStyle(.borderedProminent).disabled(urls.isEmpty || !Runtime.ready)
    }.padding(.horizontal,10).padding(.bottom,10)
   }
   if section=="Browser"{Browser(web:lib.web)}
   else{libraryContent}
  }.frame(width:available)
   .onDrop(of:[UTType.fileURL],isTargeted:nil){providers in
    guard dragging.isEmpty else{return false}
    return lib.dropFiles(providers)
   }
 }
 private var workspace:some View{
  GeometryReader{geo in
   let open=board.isOpen && section != "Browser"
   let limit=max(300,geo.size.width-300)
   let normal=panelWidth>0 ? panelWidth:min(540,geo.size.width*0.34)
   let target=proposedWidth ?? (board.expanded ? geo.size.width*0.68:normal)
   let width=min(limit,max(300,target))
   let available=geo.size.width-(open ? width+9:0)
   HStack(spacing:0){
    library(available)
    if open{
     panelDivider(width,limit:limit)
     CanvasPanel(board:board,clips:lib.clips,dragged:dragging,focus:clear,importFiles:{lib.dropFiles($0,canvas:true)},showOriginal:showOriginal)
      .frame(width:width)
    }
   }
   .overlay(alignment:.bottomLeading){
    VStack{
     if !toast.isEmpty{Text(toast).padding(8).background(.regularMaterial,in:Rectangle())}
     if !picked.isEmpty || !dragging.isEmpty{
      if picked.count==1,let clip=selected.first{ClipFacts(clip:clip).frame(maxWidth:min(available-16,430))}
      if available < (sidebar ? 425:635){
       HStack(spacing:15){
        Button{clear()}label:{Image(systemName:"xmark")}
        Text(String(picked.count)).monospacedDigit()
        Button("Collect"){collectSelection()}
        Button{transfer(selected,true)}label:{destinationLogo(true)}
        Button{confirmRemoval(selected)}label:{Image(systemName:"trash")}
       }.buttonStyle(.plain).padding(.horizontal,14).frame(height:42).background(Color(nsColor:.windowBackgroundColor))
      }else{actions}
     }
    }.frame(width:available).padding(.bottom,14)
   }
  }
 }
 var body:some View{
 HStack(spacing:0){
  if let reason=lib.recoveryError {
   VStack(spacing:15){
    Text("Library paused").font(.title2.bold())
    Text(reason).foregroundStyle(.secondary).multilineTextAlignment(.center)
    Text("The catalog is protected. Imports and writes are paused.").font(.callout)
    HStack{
     Button("Show files"){NSWorkspace.shared.open(root)}
     Button("Reload"){lib.reloadCatalog(recover:false)}
     Button("Recover…"){lib.reloadCatalog(recover:true)}
    }
   }.padding(40).frame(maxWidth:.infinity,maxHeight:.infinity)
  }else{
   if sidebar{rail}
   workspace
  }
 }.frame(minWidth:760,minHeight:470).background(Color(nsColor:.textBackgroundColor))
 .disabled(lib.removing)
 .overlay{if lib.removing{ProgressView("Checking originals…").padding(22).background(.regularMaterial)}}
 .onOpenURL{incoming in
  guard incoming.scheme=="inputindex",incoming.host=="collect",
        let raw=URLComponents(url:incoming,resolvingAgainstBaseURL:false)?.queryItems?.first(where:{$0.name=="url"})?.value,
        raw.count<16384,!raw.contains(where:{$0.isWhitespace}),let url=URL(string:raw),
        ["http","https"].contains(url.scheme?.lowercased() ?? ""),url.host != nil,url.user==nil,url.password==nil else{return}
  address=url.absoluteString
  if section != "Browser"{panel="import"}
  NSApp.activate(ignoringOtherApps:true)
 }
 .onChange(of:section){_,_ in clear();hovered=nil;panel="";findVisuals()}
 .onChange(of:query){_,q in clear();findVisuals()}
 .onChange(of:lib.clips.map(\.id)){old,new in
  guard lib.recoveryError==nil else{return}
  reconcileBoard()
  if !query.isEmpty{findVisuals()}
  visual.refresh()
 }
 .onChange(of:filtered.map(\.id)){_,ids in picked.formIntersection(ids)}
 .onChange(of:falOver){_,over in
  hoverTask?.cancel()
  guard over,!dragging.isEmpty,!revealed else{return}
  if dragging.count>20{feedback("Drop here to split into batches of 20");return}
  let work=DispatchWorkItem{
   guard falOver,!dragging.isEmpty,!revealed else{return}
   revealed=true
   guard let app=NSWorkspace.shared.urlForApplication(withBundleIdentifier:"ai.fal.agent") else{feedback("fal Agent unavailable");return}
   let config=NSWorkspace.OpenConfiguration()
   config.activates=true
   NSWorkspace.shared.openApplication(at:app,configuration:config){running,_ in
    DispatchQueue.main.async{running?.activate(options:[.activateAllWindows])}
   }
  }
  hoverTask=work
  DispatchQueue.main.asyncAfter(deadline:.now()+0.65,execute:work)
 }
 .onAppear{
  lib.importedToCanvas={ [weak target=board] clip in target?.collect([clip]) }
  lib.start()
  if lib.recoveryError==nil{reconcileBoard();visual.refresh()}
  gridFocused=true
 }
 .onChange(of:lib.recoveryError){_,value in if value==nil{reconcileBoard();visual.refresh()}}
 .onReceive(Timer.publish(every:300,on:.main,in:.common).autoconnect()){_ in lib.syncCloud()}
 .onReceive(Timer.publish(every:1,on:.main,in:.common).autoconnect()){_ in lib.receive()}
 .sheet(item:$preview){ImagePreview(clip:$0)}
 .sheet(item:$trimming){Trim(clip:$0,matchFrame:visual.moments[$0.id] ?? 0)}
 .background {
  Group{
   Button("Import files…"){lib.chooseFiles()}.keyboardShortcut("o",modifiers:.command)
   Button("Paste references"){
    if !lib.pasteFiles(){address=NSPasteboard.general.string(forType:.string) ?? "";lib.save(urls);address=""}
   }.keyboardShortcut("v",modifiers:[.command,.shift])
  }.frame(width:0,height:0).opacity(0)
 }
 .onPasteCommand(of:[UTType.fileURL]){providers in _=lib.dropFiles(providers)}
 .sheet(item:$inspector){c in details(c)}
 .sheet(isPresented:$picker){[found] in selection.id(found.count)}
 .sheet(isPresented:$log){
  VStack(alignment:.leading,spacing:12){
   Text("Import activity").font(.headline)
   Text(lib.lastImport).foregroundStyle(.secondary)
   ScrollView{Text(lib.errors.joined(separator:"\n\n")).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)}
   HStack{
    if lib.failedImports>0{Button("Retry failed imports"){lib.retryImports();log=false}}
    Button("Clear log"){lib.errors=[]}
    Spacer()
    Button("Done"){log=false}.keyboardShortcut(.defaultAction)
   }
  }.padding().frame(width:560,height:380)
 }
 }
 @Environment(\.accessibilityReduceMotion) private var reduceMotion
 @LocalState private var galleryPosition=ScrollPosition(idType:String.self)
 @LocalState private var showTop=false
 var gallery:some View{
  GeometryReader{geo in
   let lines=rows(filtered,geo.size.width-12,thumbnailHeight,gutter:gutter)
   let react = !reduceMotion && baseline==nil && dragging.isEmpty
   ScrollView{
    LazyVStack(spacing:gutter){
     ForEach(lines){line in
      HStack(spacing:gutter){
       ForEach(line.items){c in tile(c,compact:line.height*ratio(c)<145).frame(width:line.height*ratio(c),height:line.height)}
      }.frame(maxWidth:.infinity,alignment:.leading)
       .scrollTransition(.interactive(timingCurve:.easeOut).threshold(.visible(0.55)),axis:.vertical){row,phase in
        row.opacity(react && !phase.isIdentity ? 0.84:1)
           .scaleEffect(x:1,y:react && !phase.isIdentity ? 0.975:1)
       }
     }
    }.scrollTargetLayout().coordinateSpace(name:"tiles").padding(.horizontal,6).padding(.bottom,picked.count==1 ? 112:72)
    .onPreferenceChange(Positions.self){frames=$0}
   }
   .scrollPosition($galleryPosition)
   .task(id:gridRevealID){
    guard let id=gridRevealID else{return}
    // Resolve the row after clearing a filter, even if the old grid was empty.
    await Task.yield()
    guard !Task.isCancelled,gridRevealID==id else{return}
    defer{gridRevealID=nil}
    guard let row=lines.first(where:{$0.items.contains(where:{$0.id==id})}) else{return}
    picked=[id];anchor=id;gridFocused=true
    galleryPosition.scrollTo(id:row.id,anchor:.center)
   }
   .onScrollGeometryChange(for:Bool.self){g in
    g.contentOffset.y+g.contentInsets.top > min(220,g.containerSize.height*0.4)
   } action:{_,visible in showTop=visible}
   .overlay(alignment:.bottomTrailing){
    if showTop && dragging.isEmpty && baseline==nil{
     Button{
      withAnimation(reduceMotion ? nil:.easeOut(duration:0.28)){galleryPosition.scrollTo(edge:.top)}
     }label:{
      Image(systemName:"arrow.up").font(.system(size:15,weight:.semibold))
       .frame(width:36,height:36).background(Color(nsColor:.windowBackgroundColor))
       .contentShape(Rectangle())
     }.buttonStyle(.plain).help("Back to top").accessibilityLabel("Back to top")
      .padding(.trailing,20).padding(.bottom,picked.isEmpty ? 18:72)
    }
   }
   .focusable().focusEffectDisabled().focused($gridFocused)
   .onKeyPress(keys:["c"]){p in
    if p.modifiers == .command,canCopy{copyReferences();return .handled}
    guard p.modifiers.isEmpty,!picked.isEmpty else{return .ignored}
    collectSelection();return .handled
   }
   .onKeyPress(keys:["a"]){p in if p.modifiers.contains(.command){selectAll();return .handled};return .ignored}
   .onDeleteCommand{confirmRemoval(selected)}
   .onKeyPress(.escape){clear();return .handled}
   .onKeyPress(.space){if let c=selected.first{openPreview(c)};return .handled}
  }
 }
 func tile(_ c:Clip,compact:Bool)->some View{
  let active=picked.contains(c.id)
  return ZStack{
   Rectangle().fill(.quaternary)
   if let img=thumb(c){
    GeometryReader{g in Image(nsImage:img).resizable().scaledToFill().frame(width:g.size.width,height:g.size.height).clipped()}
   }
  }.scrubPreview(c,enabled:baseline==nil && dragging.isEmpty,hovered:hovered==c.id)
   .clipShape(Rectangle())
   .overlay{if active{Rectangle().strokeBorder(.white,lineWidth:6);Rectangle().strokeBorder(Color.indigo,lineWidth:4)}}
   .contentShape(Rectangle())
   .background(GeometryReader{g in Color.clear.preference(key:Positions.self,value:[c.id:g.frame(in:.named("tiles"))])})
   .onTapGesture{if NSApp.currentEvent?.clickCount==2{openPreview(c)}else{choose(c)}}
   .gesture(DragGesture(minimumDistance:5,coordinateSpace:.named("tiles")).onChanged{v in
    if baseline==nil{baseline=picked;brush = !picked.contains(c.id);anchor=c.id;gridFocused=true}
    let rect=CGRect(x:min(v.startLocation.x,v.location.x),y:min(v.startLocation.y,v.location.y),width:max(1,abs(v.translation.width)),height:max(1,abs(v.translation.height)))
    let hit=Set(frames.compactMap{rect.intersects($0.value) ? $0.key:nil})
    picked=brush ? (baseline ?? []).union(hit):(baseline ?? []).subtracting(hit)
   }.onEnded{_ in baseline=nil})
   .overlay{if active{grip(c,selected)}}
   .overlay(alignment:.topTrailing){
    if hovered==c.id && baseline==nil{
     HStack(spacing:10){
      Button{board.collect(active ? selected:[c])}label:{
       Image(systemName:board.layout.pieces.contains(where:{$0.id==c.id}) ? "checkmark":"plus")
        .frame(width:16,height:18).contentShape(Rectangle())
      }.help("Collect on canvas").accessibilityLabel("Collect on canvas")
      if !compact{
      Button{openPreview(c)}label:{Image(systemName:c.video ? "scissors":"eye")}.help(c.video ? "Trim and copy":"Preview")
      Button{toggleStar([c])}label:{Image(systemName:c.star ? "star.fill":"star")}
      Button{inspector=c}label:{Image(systemName:"info.circle")}.help("Tags and notes")
      Image(systemName:"circle.grid.2x2.fill").frame(width:18,height:18).overlay{grip(c,active ? selected:[c])}.help("Drag originals to fal Agent")
      }
     }.font(.system(size:12,weight:.medium)).buttonStyle(.plain).foregroundStyle(.white).padding(compact ? 4:8).background(.black.opacity(0.64),in:Rectangle()).padding(6)
    }
   }.onHover{over in if over{hovered=c.id}else if hovered==c.id{hovered=nil}}
   .contextMenu{menu(c)}
   .accessibilityLabel(c.name).accessibilityValue(active ? "Selected":"Unselected")
 }
 @ViewBuilder func menu(_ c:Clip)->some View{
 Button(c.video ? "Trim and copy":"Preview"){openPreview(c)}
 Button("Details"){inspector=c}
  Button("Collect on canvas"){board.collect(picked.contains(c.id) ? selected:[c])}
  let group=inspector==nil && picked.contains(c.id) ? selected:[c]
  Button(group.count>1 ? "Copy \(group.count) files to fal Agent":"Copy and open fal Agent"){transfer(group,true)}
  Button(group.count>1 ? "Queue \(group.count) for Figma":"Queue for Figma"){transfer(group,false)}
 Button("Refresh auto tags"){lib.tag(c)}
 Divider()
 if Cloud.enabled,c.saveFolder==nil{
  let pinned=Cloud.pinned(c.id)
  Button(pinned ? "Stop keeping offline":"Keep offline"){lib.offline(c,!pinned)}
 }
 Button("Show in Finder"){NSWorkspace.shared.activateFileViewerSelecting([c.file])}
 Button("Visit source"){if let u=URL(string:c.source){NSWorkspace.shared.open(u)}}
 let batch=group
 Button(batch.count>1 ? "Remove \(batch.count) items…":"Remove item…"){confirmRemoval(batch)}

 }
 func details(_ c:Clip)->some View{
 VStack(alignment:.leading,spacing:14){
 HStack{ClipFacts(clip:c);Spacer();Menu("Actions"){menu(c)}.fixedSize();Button("Done"){inspector=nil}.keyboardShortcut(.cancelAction)}
 if let img=thumb(c){Image(nsImage:img).resizable().scaledToFit().frame(maxWidth:.infinity,maxHeight:310)}
  if let a=c.analysis{
 HStack(spacing:5){
 ForEach(a.colors,id:\.self){hex in
 let value=Int(hex.dropFirst(),radix:16) ?? 0
 Circle().fill(Color(red:Double(value>>16)/255,green:Double((value>>8)&255)/255,blue:Double(value&255)/255)).frame(width:15,height:15).overlay(Circle().stroke(.gray.opacity(0.4))).help(hex).onTapGesture{query=hex}
 }
 Spacer()
 }
 Text(a.words.joined(separator:" · ")).font(.caption).foregroundStyle(.secondary).lineLimit(2).help(a.words.joined(separator:", "))
 }
 TextField("Notes",text:Binding(get:{lib.clips.first{$0.id==c.id}?.notes ?? ""},set:{s in if let i=lib.clips.firstIndex(where:{$0.id==c.id}){lib.clips[i].notes=s;lib.persist()}})).textFieldStyle(.plain)
 TextField("Add tags",text:Binding(get:{lib.clips.first{$0.id==c.id}?.tags ?? ""},set:{s in if let i=lib.clips.firstIndex(where:{$0.id==c.id}){lib.clips[i].tags=s;lib.persist()}})).textFieldStyle(.plain)
 }.padding(22).frame(width:450)
 }
 var selection:some View{
 VStack{
 HStack{Text("\(found.count) found").font(.title2.bold());Spacer();Button("All"){chosen=Set(found)};Button("None"){chosen=[]}}
 if found.isEmpty{Text("Scroll to load more media and scan again, or try Save page video.")}
 ScrollView{LazyVGrid(columns:[GridItem(.adaptive(minimum:145))]){
 ForEach(found,id:\.self){s in
 Button{if chosen.contains(s){chosen.remove(s)}else{chosen.insert(s)}}label:{
 AsyncImage(url:URL(string:s)){img in img.resizable().scaledToFill()}placeholder:{Image(systemName:"photo.on.rectangle")}.frame(width:145,height:145).clipped().overlay{if chosen.contains(s){Rectangle().strokeBorder(Color.indigo,lineWidth:4)}}
 }.buttonStyle(.plain).help(s)
 }
 }}
 HStack{Button("Cancel"){picker=false};Spacer();Button("Save full size · \(chosen.count)"){lib.saveItems(entries.filter{chosen.contains($0["preview"] as? String ?? "")},ref);picker=false;section="Library"}.disabled(chosen.isEmpty).buttonStyle(.borderedProminent)}
 }.padding(20).frame(width:760,height:510)
 }
}
@main struct Clippings:App {
 var body:some Scene {Window("Input Index",id:"main"){Home().tint(.indigo)}.defaultSize(width:1140,height:750).windowStyle(.hiddenTitleBar)}
}

@MainActor
private enum DestinationIcons {
 static let agent = load("FalAgent", app:"fal Agent")
 static let figma = load("Figma", app:"Figma")
 private static func load(_ name:String,app:String)->NSImage {
  if let file = Bundle.main.url(forResource:name,withExtension:"png"),
     let image = NSImage(contentsOf:file), image.isValid { return image }
  return NSWorkspace.shared.icon(forFile:"/Applications/\(app).app")
 }
}

private struct ClipFacts:View {
 let clip:Clip
 var body:some View {
  let source=[clip.source,clip.url].compactMap{URL(string:$0)}.first{["http","https"].contains($0.scheme?.lowercased() ?? "") && $0.host != nil}
  let ext=(clip.name as NSString).pathExtension.uppercased()
  HStack(spacing:10){
   Text(clip.size.isEmpty ? "Unknown size":clip.size+" px").monospacedDigit().fixedSize()
   Text(ext.isEmpty ? (clip.video ? "VIDEO":"IMAGE"):ext).bold().fixedSize()
   Divider().frame(height:12)
   if let url=source {
    Link(destination:url){
     HStack(spacing:3){Text(url.host ?? url.absoluteString).lineLimit(1).truncationMode(.middle);Image(systemName:"arrow.up.right")}
    }.buttonStyle(.plain).help(url.absoluteString).accessibilityLabel("Source "+url.absoluteString)
   }else{Text("No source").foregroundStyle(.secondary)}
  }.font(.system(size:11)).padding(.horizontal,12).frame(height:30)
   .background(Color(nsColor:.windowBackgroundColor))
 }
}
