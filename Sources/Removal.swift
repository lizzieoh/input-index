import Foundation

enum Removal {
 struct Result { var ids=Set<String>();var errors=[String]() }
 // Runs on the same serial queue as cloud work. Validate all copies of an item before
 // committing its removal. An interrupted operation can leave files, never a replayed Trash.
 static func run(_ clips:[Clip], selection:Set<String>, trash:Bool, directory:URL=root,
                 move:(URL)throws->Void = {try FileManager.default.trashItem(at:$0,resultingItemURL:nil)},
                 write:([Clip])throws->Void) -> Result {
  let fm=FileManager.default
  var result=Result(),moves=[String:[URL]]()
  for c in clips where selection.contains(c.id){
   do{
    if trash {
     guard c.valid else{throw CocoaError(.fileReadCorruptFile)}
     let options=Cloud.enabled && c.saveFolder==nil
       ? [Cloud.folder.appendingPathComponent(c.name),root.appendingPathComponent(c.name)] : [c.file]
     let files=options.filter{fm.fileExists(atPath:$0.path)}
     guard !files.isEmpty else{throw CocoaError(.fileNoSuchFile)}
     for file in files {try Cloud.verify(file,c.id)}
     moves[c.id]=files
    }
    result.ids.insert(c.id)
   }catch{result.errors.append(c.name+" • File missing, changed or unavailable. "+error.localizedDescription)}
  }
  guard !result.ids.isEmpty else{return result}
  let journal=directory.appendingPathComponent(".trash-pending.json")
  do {
   if trash {
    try JSONEncoder().encode(clips.filter{result.ids.contains($0.id)}).write(to:journal,options:.atomic)
   }
   try write(clips.filter{!result.ids.contains($0.id)})
  }catch{
   result.errors.append("No files moved. "+error.localizedDescription)
   result.ids=[]
   if trash{try? fm.removeItem(at:journal)}
   return result
  }
  guard trash else{return result}
  var restore=Set<String>()
  for c in clips where result.ids.contains(c.id) {
   do{
    for file in moves[c.id] ?? [] {
     // A sync provider or external editor could have changed the path since preflight.
     try Cloud.verify(file,c.id)
     try move(file)
    }
    if c.saveFolder==nil && Cloud.pinned(c.id){try? fm.removeItem(at:Cloud.pin(c.id))}
   }catch{
    result.errors.append(c.name+" • "+error.localizedDescription)
    if (moves[c.id] ?? []).contains(where:{fm.fileExists(atPath:$0.path)}){restore.insert(c.id)}
   }
  }
  if !restore.isEmpty {
   let removed=result.ids.subtracting(restore)
   do {try write(clips.filter{!removed.contains($0.id)});result.ids=removed}
   catch {result.errors.append("Unable to restore entries. Check the pending removal file in the library.");return result}
  }
  try? fm.removeItem(at:journal)
  return result
 }
}
