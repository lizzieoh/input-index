import Foundation
import AppKit
import UniformTypeIdentifiers

extension Library {
 var inbox:URL{support.appendingPathComponent("Inbox3")}
 var localInbox:URL{support.appendingPathComponent("FileImports")}
 func packets(_ ext:String)->[URL]{
  [inbox,localInbox].flatMap{folder -> [URL] in
   let list=(try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:[.creationDateKey])) ?? []
   return list.filter{$0.pathExtension==ext}
  }.sorted{(($0.creationTime) < ($1.creationTime))}
 }
 func saveItems(_ items:[[String:Any]],_ page:String){
  do{try ImportPacket.create(items,page:page,folder:inbox,destination:savePath);receive()}
  catch{errors.append(error.localizedDescription)}
 }
 func save(_ urls:[String]){
  var seen=Set<String>()
  saveItems(urls.filter{seen.insert($0).inserted}.map{["preview":$0]},"")
 }
 func retryImports(){
  for file in packets("failed"){
   do{var batch=try ImportPacket(file);try batch.retry()}catch{errors.append(error.localizedDescription)}
  }
  receive()
 }
 func receive(){
  guard recoveryError==nil,!removing,!importing,!preparingPrints,Runtime.ready else{return}
  let failures=packets("failed")
  if failedImports != failures.count{
   failedImports=failures.count
   if errors.isEmpty{
    for f in failures{for item in (try? ImportPacket(f).failed) ?? []{
     errors.append((item["preview"] as? String ?? "Reference")+"\n"+(item["failure"] as? String ?? "Failed"))
    }}
   }
  }
  guard let file=packets("json").first else{if jobs != 0{jobs=0};return}
  do{
   var packet=try ImportPacket(file)
   if packet.data["destination"]==nil{
    packet.data["destination"]=savePath
    try JSONSerialization.data(withJSONObject:packet.data).write(to:file,options:.atomic)
   }
   guard let item=packet.items.first else{try packet.checkpoint();return}
   let metadata=try JSONSerialization.data(withJSONObject:item)
   let local=file.deletingLastPathComponent().standardizedFileURL.path==localInbox.standardizedFileURL.path
   let link=item["preview"] as? String ?? ""
   guard !link.isEmpty,!link.contains("\0"),metadata.count<120000,packet.page.utf8.count<20000,!packet.page.contains("\0"),
         local ? link.hasPrefix("/") : ["https","http"].contains(URL(string:link)?.scheme?.lowercased() ?? "") else{
    try packet.checkpoint("Invalid reference.");return
   }
   jobs=packet.remaining
   importing=true
   let batch=packet
   queue.async{
    let result=Self.download(link,batch.page,metadata,batch.data["destination"] as? String ?? "",local)
    DispatchQueue.main.async{self.whenStable{self.complete(batch,result,link)}}
   }
  }catch{
   if lastQueueError != error.localizedDescription{lastQueueError=error.localizedDescription;errors.append(lastQueueError)}
   if error is DecodingError || (error as NSError).code==3840 || error is LibraryError {
    try? FileManager.default.moveItem(at:file,to:file.deletingPathExtension().appendingPathExtension("invalid"))
   }
  }
 }
 private static func download(_ link:String,_ page:String,_ metadata:Data,_ dest:String,_ local:Bool)->Result<Clip,Error>{
  Result{
   let proc=Process(),pipe=Pipe()
   proc.executableURL=Runtime.python
   proc.environment=ProcessInfo.processInfo.environment.merging(["INPUT_INDEX_FOLDER":dest]){_,new in new}
   proc.currentDirectoryURL=root
   proc.arguments=["-I","-B",Runtime.resources.appendingPathComponent("save.py").path,link,page,String(decoding:metadata,as:UTF8.self)]+(local ? ["--local"]:[])
   proc.standardOutput=pipe
   proc.standardError=pipe
   try proc.run()
   let data=pipe.fileHandleForReading.readDataToEndOfFile()
   proc.waitUntilExit()
   guard proc.terminationStatus==0,let clip=try? JSONDecoder().decode(Clip.self,from:data) else{
    throw LibraryError(String(decoding:data.prefix(1024),as:UTF8.self))
   }
   return clip
  }
 }
 private func complete(_ batch:ImportPacket,_ result:Result<Clip,Error>,_ link:String){
  importing=false
  guard recoveryError==nil else{return}
  var packet=batch
  var failure:String?
  do{
   let c=try accept(result.get())
   if packet.data["canvas"] as? Bool==true{importedToCanvas?(c)}
   if Cloud.enabled,c.saveFolder==nil{
    storageQueue.async{
     do{try Cloud.sync(c.name,c.id)}catch{
      DispatchQueue.main.async{self.cloudStatus="Dropbox · pending retry"}
     }
    }
   }
  }catch{
   if recoveryError != nil{return}
   failure=error.localizedDescription
   errors.append(link+"\n"+error.localizedDescription)
  }
  do{
   try packet.checkpoint(failure)
   lastImport="\(packet.saved) saved · \(packet.failed.count) failed · \(packet.remaining) queued"
   jobs=packet.remaining
   receive()
  }catch{recoveryError="Couldn’t record download progress. "+error.localizedDescription}
 }
 func chooseFiles(){
  let picker=NSOpenPanel()
  picker.allowedContentTypes=[.image,.movie,.video]
  picker.allowsMultipleSelection=true
  picker.prompt="Import"
  if picker.runModal() == .OK{importFiles(picker.urls)}
 }
 func importFiles(_ urls:[URL],canvas:Bool=false){
  let files=urls.filter{$0.isFileURL && !$0.hasDirectoryPath}
  guard !files.isEmpty else{return}
  do{try ImportPacket.create(files.map{["preview":$0.path]},page:"",folder:localInbox,canvas:canvas,destination:savePath);receive()}
  catch{errors.append(error.localizedDescription)}
 }
 func pasteFiles()->Bool{
  guard let urls=NSPasteboard.general.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL],!urls.isEmpty else{return false}
  importFiles(urls);return true
 }
 func dropFiles(_ providers:[NSItemProvider],canvas:Bool=false)->Bool{
  let files=providers.filter{$0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)}
  guard !files.isEmpty else{return false}
  Task{@MainActor in
   var urls=[URL]()
   for file in files{
    do{
     let data=try await file.loadItem(forTypeIdentifier:UTType.fileURL.identifier)
     if let value=data as? URL{urls.append(value)}
     else if let value=data as? Data,let url=URL(dataRepresentation:value,relativeTo:nil){urls.append(url)}
    }catch{errors.append(error.localizedDescription)}
   }
   importFiles(urls,canvas:canvas)
  }
  return true
 }
}
private extension URL {
 var creationTime:Date{(try? resourceValues(forKeys:[.creationDateKey]).creationDate) ?? .distantPast}
}
