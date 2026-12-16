import Foundation

enum FigmaQueue {
 static func files(_ id:String,in folder:URL)->[URL] {
  let list=(try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)) ?? []
  return list.filter{ url in
   guard ["clip","paused"].contains(url.pathExtension) else{return false}
   let key=url.deletingPathExtension().lastPathComponent
   return key==id || key.hasPrefix(id+"-")
  }
 }
 static func cancel(_ id:String,in folder:URL)throws{
  for file in files(id,in:folder) {try FileManager.default.removeItem(at:file)}
 }
 static func enqueue(_ c:Clip,in folder:URL)throws{
  guard c.valid else{throw CocoaError(.fileReadCorruptFile)}
  try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
  if files(c.id,in:folder).contains(where:{$0.pathExtension=="clip" && (try? String(contentsOf:$0,encoding:.utf8))==(c.instance?.uuidString ?? "")}) {return}
  try cancel(c.id,in:folder)
  let job=folder.appendingPathComponent(c.id+"-"+UUID().uuidString+".clip")
  try Data((c.instance?.uuidString ?? "").utf8).write(to:job,options:.atomic)
 }
}
