import AppKit

extension Library {
 func loadCatalog(){
  do{
   try catalog.open()
   clips=catalog.rows
   recoveryError=nil
   let journal=root.appendingPathComponent(".trash-pending.json")
   if FileManager.default.fileExists(atPath:journal.path) {
    let archive=root.appendingPathComponent(".interrupted-removal-\(UUID()).json")
    try FileManager.default.moveItem(at:journal,to:archive)
    errors.append("An interrupted removal was stopped. Check Trash and retained originals. Records saved in "+archive.path)
   }
  } catch {recoveryError=error.localizedDescription}
 }
 func reloadCatalog(recover:Bool){
  guard !removing,!importing else{return}
  if recover {
   do{
    let items=try catalog.recovery()
    let alert=NSAlert()
    alert.messageText="Recover \(items.count) references?"
    alert.informativeText="Valid entries will be combined with available files from a recent backup. This can restore previously removed references. The damaged catalog will be preserved."
    alert.addButton(withTitle:"Cancel")
    alert.addButton(withTitle:"Recover")
    guard alert.runModal() == .alertSecondButtonReturn else{return}
    try catalog.restore(items)
   }catch{recoveryError=error.localizedDescription;return}
  }
  loadCatalog()
  guard recoveryError==nil else{return}
  started=false
  start()
 }
 @discardableResult func commit(_ next:[Clip],checkpoint:Bool=false)->Bool{
  guard recoveryError==nil,!removing else{return false}
  do{try catalog.save(next,checkpoint:checkpoint);clips=next;return true}
  catch{recoveryError=error.localizedDescription;errors.append(error.localizedDescription);return false}
 }
 func persist(){
  if !commit(clips) {clips=catalog.rows}
 }
 func send(_ c:Clip) {
  guard recoveryError==nil,!removing,let current=clips.first(where:{$0.id==c.id}) else{return}
  do{try FigmaQueue.enqueue(current,in:outbox);status="Queued for Figma"}
  catch{errors.append(error.localizedDescription)}
 }
 func remove(_ items:[Clip],trash:Bool,completion:@escaping(Set<String>)->Void){
  guard recoveryError==nil,!removing else{return}
  removing=true
  let snapshot=clips, ids=Set(items.map(\.id))
  storageQueue.async{
   var checkpoint=true
   var result=Removal.run(snapshot,selection:ids,trash:trash){next in
    try self.catalog.save(next,checkpoint:checkpoint)
    checkpoint=false
   }
   for id in result.ids {
    do{try FigmaQueue.cancel(id,in:self.outbox)}
    catch{result.errors.append("Couldn’t clear a Figma request. "+error.localizedDescription)}
   }
   let outcome=result
   DispatchQueue.main.async{
    self.clips=self.catalog.rows
    for id in outcome.ids{self.prints[id]=nil}
    self.errors+=outcome.errors
    self.removing=false
    completion(outcome.ids)
    let callbacks=self.afterRemoval
    self.afterRemoval.removeAll()
    for action in callbacks {action()}
   }
  }
 }
 func whenStable(_ action:@escaping()->Void){
  if removing{afterRemoval.append(action)}else{action()}
 }
}
