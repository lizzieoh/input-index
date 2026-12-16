import SwiftUI

extension Library{
 func syncCloud(){
  guard recoveryError==nil,!removing,Cloud.enabled,!syncing else{return}
  syncing=true
  let snapshot=clips.filter{$0.saveFolder==nil}
  storageQueue.async{
   var failures=0,local=0
   for item in snapshot{
    do{try Cloud.sync(item.name,item.id)}catch{failures+=1}
    if Cloud.fm.fileExists(atPath:root.appendingPathComponent(item.name).path){local+=1}
   }
   let summary="Dropbox · "+String(local)+" local originals"+(failures>0 ? " · "+String(failures)+" pending retry":"")
   DispatchQueue.main.async{self.syncing=false;self.cloudStatus=summary}
  }
 }
 func offline(_ c:Clip,_ keep:Bool){
  guard recoveryError==nil,!removing else{return}
  status=keep ? "Downloading original…":"Freeing space…"
  storageQueue.async{
   do{
    if keep{try Cloud.keep(c.name,c.id)}
    else{
     if Cloud.pinned(c.id){try Cloud.fm.removeItem(at:Cloud.pin(c.id))}
     try Cloud.sync(c.name,c.id,force:true)
    }
    DispatchQueue.main.async{self.status=keep ? "Available offline":"Offline pin removed";self.syncCloud()}
   }catch{
    DispatchQueue.main.async{self.errors.append(c.name+" • "+error.localizedDescription);self.status="Check Dropbox sync"}
   }
  }
 }
}
