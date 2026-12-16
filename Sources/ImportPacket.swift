import Foundation

/// Chrome and MCP write the existing Inbox3 format. Local files can only enter through
/// the app's separate, trusted picker/drop inbox. Never treat a browser URL as a file.
struct ImportPacket {
 typealias Item=[String:Any]
 let path:URL
 var data:Item
 var items:[Item]
 var failed:[Item]
 var page:String{data["page"] as? String ?? ""}
 var saved:Int{data["saved"] as? Int ?? 0}
 var remaining:Int{items.count}
 var receipt:URL{path.deletingPathExtension().appendingPathExtension("receipt")}
 init(_ url:URL)throws{
  let raw=try Data(contentsOf:url)
  guard let dict=try JSONSerialization.jsonObject(with:raw) as? Item,let list=dict["items"] as? [Item] else{throw LibraryError("Unreadable import request.")}
  path=url;data=dict;items=list;failed=dict["failed"] as? [Item] ?? []
 }
 static func create(_ items:[Item],page:String,folder:URL,canvas:Bool=false,destination:String="")throws{
  guard !items.isEmpty else{return}
  try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
  let packet:Item=["items":items,"page":page,"canvas":canvas,"destination":destination]
  try JSONSerialization.data(withJSONObject:packet).write(to:folder.appendingPathComponent(UUID().uuidString+".json"),options:.atomic)
 }
 mutating func checkpoint(_ error:String?=nil)throws{
  if !items.isEmpty{
   var first=items.removeFirst()
   if let error {first["failure"]=String(error.prefix(450));failed.append(first)}
   else{data["saved"]=saved+1}
  }
  data["items"]=items;data["failed"]=failed
  try JSONSerialization.data(withJSONObject:data).write(to:path,options:.atomic)
  let result:Item=["saved":saved,"remaining":remaining,"failed":failed.count,
                   "preview":failed.filter{($0["failure"] as? String ?? "").contains("Preview only")}.count]
  try JSONSerialization.data(withJSONObject:result).write(to:receipt,options:.atomic)
  if items.isEmpty{
   if failed.isEmpty {try FileManager.default.removeItem(at:path)}
   else{try FileManager.default.moveItem(at:path,to:path.deletingPathExtension().appendingPathExtension("failed"))}
  }
 }
 mutating func retry()throws{
  // A previous retry may have been interrupted between the write and the rename.
  if !failed.isEmpty {data["items"]=failed.map{item in var clean=item;clean.removeValue(forKey:"failure");return clean}}
  data["failed"]=[Item]()
  try JSONSerialization.data(withJSONObject:data).write(to:path,options:.atomic)
  try FileManager.default.moveItem(at:path,to:path.deletingPathExtension().appendingPathExtension("json"))
 }
}
