import Foundation
import Combine

final class VisualSearch:ObservableObject {
 @Published var scores=[String:Double]()
 @Published var busy=false
 @Published var unavailable=false
 @Published var indexing=false
 private var revision=0
 private var pending:Task<Void,Never>?
 private var expansions=[String:String]()
 @Published var keywords=""
 private var rerun=false
 private var current=""
 private static func run(_ args:[String])throws->Data{
  let task=Process()
  let output=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try Data().write(to:output)
  defer{try? FileManager.default.removeItem(at:output)}
  let handle=try FileHandle(forWritingTo:output)
  defer{try? handle.close()}
  task.executableURL=Runtime.python
  let script=Bundle.main.resourceURL!.appendingPathComponent("search.py")
  task.arguments=["-I","-B",script.path]+args
  task.standardOutput=handle
  task.standardError=FileHandle.nullDevice
  try task.run()
  task.waitUntilExit()
  if task.terminationStatus != 0{throw CocoaError(.fileReadUnknown)}
  return try Data(contentsOf:output)
 }
 func refresh(){
  if indexing{rerun=true;return}
  indexing=true
  DispatchQueue.global(qos:.utility).async{
   let ok=(try? Self.run(["index"])) != nil
   DispatchQueue.main.async{
    self.indexing=false
    if !ok{self.unavailable=true}
    if self.rerun{self.rerun=false;self.refresh()}
    else if ok && !self.current.isEmpty{self.find(self.current)}
   }
  }
 }
 func find(_ raw:String){
  current=raw
  pending?.cancel()
  revision+=1
  let token=revision,q=raw.trimmingCharacters(in:.whitespacesAndNewlines)
  scores=[:];busy=false;keywords=""
  guard q.count>=2,!q.hasPrefix("oldest:"),!q.hasPrefix("#") else{return}
  busy=true
  pending=Task{ @MainActor [weak self] in
   try? await Task.sleep(for:.milliseconds(320))
   guard !Task.isCancelled,let self else{return}
   var scene=self.expansions[q] ?? ""
   if scene.isEmpty,let intent=try? await SearchIntent.interpret(String(q.prefix(300))){
    scene=intent.scene.components(separatedBy:":").last?.replacingOccurrences(of:"*",with:"").split(whereSeparator:{$0.isWhitespace}).joined(separator:" ") ?? ""
    if self.expansions.count>200{self.expansions.removeAll()}
    self.expansions[q]=scene
   }
   guard !Task.isCancelled,token==self.revision else{return}
   self.keywords=scene
   let prompt=scene
   let result=await Task.detached(priority:.userInitiated){
    try? JSONDecoder().decode([String:Double].self,from:Self.run(["query",String(q.prefix(400)),prompt]))
   }.value
   guard !Task.isCancelled,token==self.revision else{return}
   self.scores=result ?? [:];self.busy=false;self.unavailable=result==nil
  }
 }
}
