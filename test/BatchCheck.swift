import Foundation
let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let indexFile=root.appendingPathComponent(".library.json")
struct Clip:Codable{
 let id:String
 var saveFolder:String?
 var name:String{"Clippings-test-"+id+".txt"}
 var file:URL{root.appendingPathComponent(name)}
}
class Library{
 var clips=(0..<15).map{_ in Clip(id:UUID().uuidString)}
 var prints=[String:Int]()
 var errors=[String]()
}
@main struct Check {
 static func main()throws{
  let fm=FileManager.default
  try fm.createDirectory(at:root,withIntermediateDirectories:true)
  defer{try? fm.removeItem(at:root)}
  let lib=Library(),original=lib.clips
  for c in original{try Data("test".utf8).write(to:c.file)}
  let batch=Array(original[1...13])
  let removed=lib.removeBatch(batch,trash:true,move:{url in try fm.moveItem(at:url,to:url.appendingPathExtension("trash"))})
  precondition(removed==Set(batch.map(\.id)))
  let saved=try JSONDecoder().decode([Clip].self,from:Data(contentsOf:indexFile))
  precondition(saved.map(\.id)==[original[0].id,original[14].id])
  let partial=lib.removeBatch(lib.clips,trash:true,move:{url in if url==original[0].file{throw CocoaError(.fileWriteNoPermission)};try fm.moveItem(at:url,to:url.appendingPathExtension("trash"))})
  precondition(partial.count==1 && lib.errors.count==1 && lib.clips.first?.id==original[0].id)
  let kept=lib.removeBatch(lib.clips,trash:false)
  precondition(kept.count==1 && lib.clips.isEmpty && fm.fileExists(atPath:original[0].file.path))
  print("13-item batch, saved index, partial failure and keep-files passed")
 }
}
