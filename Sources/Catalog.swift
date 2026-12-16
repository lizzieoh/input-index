import Foundation

let libraryName = Bundle.main.bundleIdentifier == "studio.lizzie.Clippings" ? "Clippings" : "Input Index"
let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures/"+libraryName)
let indexFile = root.appendingPathComponent(".library.json")
let support = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/"+libraryName)

struct Clip: Codable,Identifiable {
 let id,name,source,url,size:String
 let video:Bool
 var related:[String]?
 var analysis:Analysis?
 var notes:String?
 var tags:String
 var star:Bool
 var saveFolder:String?
 // A content hash changes on upgrade and repeats on reimport. Keep these identities separate.
 var instance:UUID?
 var replaces:[String]?
 var managed:Bool?
 var file:URL { saveFolder.map{URL(fileURLWithPath:$0,isDirectory:true).appendingPathComponent(name)} ?? Cloud.file(name) }
 var valid:Bool {
  id.utf8.count==64 && id.utf8.allSatisfy{(48...57).contains($0) || (97...102).contains($0)} &&
  !name.isEmpty && !name.hasPrefix(".") && !name.contains("/") && !name.contains("\0") &&
  (saveFolder?.hasPrefix("/") ?? true)
 }
}

struct LibraryError:LocalizedError {
 let message:String
 init(_ message:String){self.message=message}
 var errorDescription:String?{message}
}

/// Only a successfully decoded revision may be updated. Never interpret an I/O error as first run.
final class Catalog {
 let url:URL
 private let fm=FileManager.default
 private var previous:Data?
 private var checked=false
 private var lastSnapshot=Date.distantPast
 private(set) var rows=[Clip]()
 var backups:URL {url.deletingLastPathComponent().appendingPathComponent(".catalog-backups")}
 init(_ url:URL=indexFile){self.url=url}
 private func read()throws->Data?{
  do{return try Data(contentsOf:url)}
  catch let e as CocoaError where e.code == .fileReadNoSuchFile{return nil}
 }
 private func snapshots()throws->[URL]{
  do{return try fm.contentsOfDirectory(at:backups,includingPropertiesForKeys:nil)
   .filter{$0.lastPathComponent.hasPrefix("good-") && $0.pathExtension=="json"}.sorted{$0.path>$1.path}}
  catch let e as CocoaError where e.code == .fileReadNoSuchFile{return []}
 }
 static func decode(_ data:Data)throws->[Clip]{
  let result=try JSONDecoder().decode([Clip].self,from:data)
  guard result.allSatisfy(\.valid), Set(result.map(\.id)).count==result.count else {
   throw LibraryError("Invalid or repeated library entry.")
  }
  return result
 }
 func open()throws{
  checked=false
  try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
  let bytes=try read()
  previous=bytes
  if let bytes { rows=try Self.decode(bytes) }
  else {
   let dir=url.deletingLastPathComponent()
   guard try snapshots().isEmpty, !fm.fileExists(atPath:dir.appendingPathComponent(".thumbs").path) else{
    throw LibraryError("Library index missing. Check the library folder or recover a backup.")
   }
   rows=[]
   try Data("[]".utf8).write(to:url,options:.withoutOverwriting)
   previous=Data("[]".utf8)
  }
  checked=true
 }
 func save(_ next:[Clip],checkpoint:Bool=false)throws{
  guard checked,let previous,try read()==previous else{
   throw LibraryError("The library changed or is unavailable. Reload it before saving.")
  }
  guard Set(next.map(\.id)).count==next.count,next.allSatisfy(\.valid) else{throw LibraryError("Invalid library entry.")}
  let data=try JSONEncoder().encode(next)
  if checkpoint || Date().timeIntervalSince(lastSnapshot)>300 {
   try fm.createDirectory(at:backups,withIntermediateDirectories:true)
   let snapshot=backups.appendingPathComponent("good-\(Date().timeIntervalSince1970)-\(UUID()).json")
   try previous.write(to:snapshot,options:.atomic)
   if !rows.isEmpty {lastSnapshot=Date()}
   for old in try snapshots().dropFirst(6){try? fm.removeItem(at:old)}
  }
  try data.write(to:url,options:.atomic)
  self.previous=data
  rows=next
 }
 // Called only after an explicit recovery choice. Preserve the rejected bytes for inspection.
 func recovery()throws->[Clip]{
  guard try read()==previous else{throw LibraryError("The file changed. Try Reload first.")}
  if let previous, (try? Self.decode(previous)) != nil {
   throw LibraryError("The library is readable. Try Reload.")
  }
  var seen=Set<String>(),recovered=[Clip]()
  if let previous,let list=try? JSONSerialization.jsonObject(with:previous) as? [Any] {
   for item in list where JSONSerialization.isValidJSONObject(item) {
    guard let data=try? JSONSerialization.data(withJSONObject:item),
          let row=try? JSONDecoder().decode(Clip.self,from:data),row.valid,seen.insert(row.id).inserted else{continue}
    recovered.append(row)
   }
  }
  for file in try snapshots() {
   guard let data=try? Data(contentsOf:file),let valid=try? Self.decode(data) else{continue}
   // A snapshot may contain intentionally removed records. Use it only for missing rows.
   for row in valid where seen.insert(row.id).inserted && fm.fileExists(atPath:row.file.path){recovered.append(row)}
   if !recovered.isEmpty {break}
  }
  guard !recovered.isEmpty else{throw LibraryError("No valid entries could be recovered. The original index has been preserved.")}
  return recovered
 }
 func restore(_ recovered:[Clip])throws{
  guard !recovered.isEmpty,try read()==previous else{throw LibraryError("Check the library and try Reload.")}
  try fm.createDirectory(at:backups,withIntermediateDirectories:true)
  if let previous {try previous.write(to:backups.appendingPathComponent("rejected-\(UUID()).json"),options:.atomic)}
  let bytes=try JSONEncoder().encode(recovered)
  _=try Self.decode(bytes)
  try bytes.write(to:url,options:.atomic)
  try open()
 }
}
