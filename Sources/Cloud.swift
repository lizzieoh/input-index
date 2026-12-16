import Foundation
import CryptoKit

enum Cloud {
 static let folder=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/CloudStorage/Dropbox/"+libraryName)
 static let flag=root.appendingPathComponent(".dropbox-enabled")
 static let enabled=FileManager.default.fileExists(atPath:flag.path)
 static let fm=FileManager.default
 static func pin(_ id:String)->URL{root.appendingPathComponent(".offline/"+id)}
 static func pinned(_ id:String)->Bool{fm.fileExists(atPath:pin(id).path)}
 static func file(_ name:String)->URL{
  let local=root.appendingPathComponent(name)
  if fm.fileExists(atPath:local.path) || !enabled{return local}
  return folder.appendingPathComponent(name)
 }
 static func cold(_ url:URL)->Bool{
  var info=stat()
  return lstat(url.path,&info)==0 && (info.st_flags & 0x40000000) != 0
 }
 static func verify(_ url:URL,_ id:String)throws{
  let values=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey])
  guard values.isRegularFile==true,values.isSymbolicLink != true,
        !url.hasDirectoryPath else{throw CocoaError(.fileReadCorruptFile)}
  let h=try FileHandle(forReadingFrom:url)
  defer{try? h.close()}
  var hash=SHA256()
  while let chunk=try h.read(upToCount:1048576),!chunk.isEmpty{hash.update(data:chunk)}
  guard hash.finalize().map({String(format:"%02x",$0)}).joined()==id else{throw CocoaError(.fileReadCorruptFile)}
 }
 static func validate(_ name:String,_ id:String)throws{
  guard !name.contains("/"),!name.hasPrefix("."),id.count==64,id.allSatisfy({$0.isHexDigit}),
        name.contains("-"+id.prefix(16)+"."),
        try folder.resourceValues(forKeys:[.isDirectoryKey]).isDirectory==true,
        try folder.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink != true
  else{throw CocoaError(.fileReadInvalidFileName)}
 }
 static func keep(_ name:String,_ id:String)throws{
  try validate(name,id)
  let local=root.appendingPathComponent(name)
  try fm.createDirectory(at:pin(id).deletingLastPathComponent(),withIntermediateDirectories:true)
  if !fm.fileExists(atPath:local.path){
   let tmp=root.appendingPathComponent(".pin-"+UUID().uuidString)
   defer{try? fm.removeItem(at:tmp)}
   try fm.copyItem(at:folder.appendingPathComponent(name),to:tmp)
   try verify(tmp,id)
   try fm.moveItem(at:tmp,to:local)
  }
  try verify(local,id)
  try Data().write(to:pin(id),options:.atomic)
 }
 static func sync(_ name:String,_ id:String,force:Bool=false)throws{
  try validate(name,id)
  let local=root.appendingPathComponent(name),remote=folder.appendingPathComponent(name)
  let exists=fm.fileExists(atPath:local.path)
  if !fm.fileExists(atPath:remote.path){
   try verify(local,id)
   try fm.copyItem(at:local,to:remote)
   try verify(remote,id)
   return
  }
  if pinned(id){return}
  if !exists{
   if cold(remote){return}
   var st=stat()
   guard lstat(remote.path,&st)==0,force || Date().timeIntervalSince1970-Double(max(st.st_atimespec.tv_sec,st.st_ctimespec.tv_sec))>86400 else{return}
   try fm.evictUbiquitousItem(at:remote)
   return
  }
  // Never release the staging copy on an upload error, conflict, or failed eviction.
  try verify(local,id)
  try verify(remote,id)
  try fm.evictUbiquitousItem(at:remote)
  guard cold(remote),!pinned(id),
        try local.resourceValues(forKeys:[.fileSizeKey]).fileSize==remote.resourceValues(forKeys:[.fileSizeKey]).fileSize
  else{throw CocoaError(.fileWriteUnknown)}
  try verify(local,id)
  try fm.removeItem(at:local)
 }
}
