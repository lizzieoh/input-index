import Foundation
import CryptoKit

@main struct BatchCheck {
 static func main()throws{
  let fm=FileManager.default,dir=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try fm.createDirectory(at:dir,withIntermediateDirectories:true)
  defer {try? fm.removeItem(at:dir)}
  let index=dir.appendingPathComponent(".library.json"),db=Catalog(index)
  func clip(_ text:String)throws->Clip{
   let data=Data(text.utf8),id=SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()
   let c=Clip(id:id,name:text+".png",source:"",url:"",size:"22 × 17",video:false,tags:"",star:false,saveFolder:dir.path,instance:UUID())
   try data.write(to:c.file)
   return c
  }
  let a=try clip("one"), b=try clip("two")
  try db.open()
  try db.save([a,b])
  try db.save([a,b],checkpoint:true)
  precondition((try? db.save([a,a]))==nil)
  let malformed=Data("[{},1]".utf8)
  try malformed.write(to:index)
  precondition((try? db.save([]))==nil)
  precondition((try? db.open())==nil && (try? db.save([]))==nil)
  try db.restore(db.recovery())
  precondition(db.rows.count==2)
  let copies=try fm.contentsOfDirectory(at:db.backups,includingPropertiesForKeys:nil)
  precondition(copies.contains{(try? Data(contentsOf:$0))==malformed})
  var touched=[URL]()
  let failed=Removal.run(db.rows,selection:[a.id],trash:true,directory:dir,move:{touched.append($0)}){_ in throw CocoaError(.fileWriteOutOfSpace)}
  precondition(failed.ids.isEmpty && touched.isEmpty && db.rows.count==2)
  try Data("replaced".utf8).write(to:b.file)
  let removed=Removal.run(db.rows,selection:[a.id,b.id],trash:true,directory:dir,move:{
   precondition(db.rows.map(\.id)==[b.id])
   touched.append($0)
  }){try db.save($0)}
  precondition(removed.ids==[a.id] && removed.errors.count==1 && touched==[a.file])
  try db.save([a,b])
  let partial=Removal.run(db.rows,selection:[a.id],trash:true,directory:dir,move:{_ in throw CocoaError(.fileWriteNoPermission)}){try db.save($0)}
  precondition(partial.ids.isEmpty && db.rows.count==2)
  try FigmaQueue.enqueue(a,in:dir)
  try FigmaQueue.enqueue(a,in:dir)
  let jobs=FigmaQueue.files(a.id,in:dir)
  precondition(jobs.count==1)
  var fresh=a;fresh.instance=UUID()
  try FigmaQueue.enqueue(fresh,in:dir)
  let newJobs=FigmaQueue.files(a.id,in:dir)
  precondition(newJobs.count==1 && newJobs != jobs)
  try FigmaQueue.cancel(a.id,in:dir)
  precondition(FigmaQueue.files(a.id,in:dir).isEmpty)
  let inbox=dir.appendingPathComponent("inbox")
  try ImportPacket.create([["preview":"one"],["preview":"two"]],page:"",folder:inbox)
  let path=try fm.contentsOfDirectory(at:inbox,includingPropertiesForKeys:nil)[0]
  var packet=try ImportPacket(path)
  try packet.checkpoint()
  packet=try ImportPacket(path)
  precondition(packet.remaining==1 && packet.saved==1)
  try packet.checkpoint("Preview only")
  let paused=path.deletingPathExtension().appendingPathExtension("failed")
  packet=try ImportPacket(paused)
  precondition(packet.failed.count==1)
  try packet.retry()
  packet=try ImportPacket(path)
  precondition(packet.remaining==1 && packet.saved==1 && packet.failed.isEmpty)
  try packet.checkpoint()
  precondition(packet.saved==2 && !fm.fileExists(atPath:path.path))
  if CommandLine.arguments.count>1 {
   let data=try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1]))
   print("Read-only catalog compatibility:",try Catalog.decode(data).count)
  }
  print("Catalog recovery, guarded removal, transfer identity and import resumption passed")
 }
}
