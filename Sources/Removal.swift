import Foundation

extension Library {
 func removeBatch(_ selection:[Clip],trash:Bool,
                  move:(URL)throws->Void = {try FileManager.default.trashItem(at:$0,resultingItemURL:nil)},
                  write:([Clip])throws->Void = {try JSONEncoder().encode($0).write(to:indexFile,options:.atomic)}) -> Set<String> {
  let ids=Set(selection.map(\.id))
  var removed=Set<String>()
  for c in clips where ids.contains(c.id){
   do{
    if trash{
     guard !c.name.contains("/"),!c.name.hasPrefix("."),c.file.lastPathComponent==c.name,
           try c.file.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile==true
     else{throw CocoaError(.fileWriteNoPermission)}
     let local=root.appendingPathComponent(c.name)
     if Cloud.enabled,c.saveFolder==nil{
      let remote=Cloud.folder.appendingPathComponent(c.name)
      if Cloud.fm.fileExists(atPath:remote.path){try move(remote)}
      if Cloud.fm.fileExists(atPath:local.path){try move(local)}
      if Cloud.pinned(c.id){try? Cloud.fm.removeItem(at:Cloud.pin(c.id))}
     }else{
      if c.saveFolder != nil {try Cloud.verify(c.file,c.id)}
      try move(c.file)
     }
    }
    removed.insert(c.id)
   }catch{errors.append(c.name+" • "+error.localizedDescription)}
  }
  guard !removed.isEmpty else{return []}
  let remaining=clips.filter{!removed.contains($0.id)}
  do{try write(remaining)}
  catch{
   errors.append("Couldn’t save the library. "+error.localizedDescription)
   if !trash{return []}
  }
  clips=remaining
  for id in removed{prints[id]=nil}
  return removed
 }
}
