import Foundation
import Combine

struct VisualResults:Decodable {
 let scores:[String:Double]
 let moments:[String:Int]
}
private actor SearchWorker {
 private var process:Process?
 private var input:FileHandle?
 private var output:FileHandle?
 func query(_ query:String,_ scene:String,_ eligible:[String]) throws -> VisualResults {
  if process?.isRunning != true{
   let p=Process(),reader=Pipe(),writer=Pipe()
   p.executableURL=Runtime.python
   p.arguments=["-I","-B",Runtime.resources.appendingPathComponent("search.py").path,"serve"]
   p.standardInput=writer;p.standardOutput=reader;p.standardError=FileHandle.nullDevice
   try p.run()
   input=writer.fileHandleForWriting;output=reader.fileHandleForReading;process=p
  }
  do{
   guard let input,let output else{throw CocoaError(.fileReadUnknown)}
   var data=try JSONSerialization.data(withJSONObject:["query":query,"scene":scene,"eligible":eligible] as [String:Any])
   data.append(10)
   try input.write(contentsOf:data)
   var response=Data()
   while response.last != 10{
    let chunk=output.availableData
    guard !chunk.isEmpty else{throw CocoaError(.fileReadUnknown)}
    response.append(chunk)
   }
   return try JSONDecoder().decode(VisualResults.self,from:response)
  }catch{
   if process?.isRunning==true{process?.terminate()}
   process=nil
   throw error
  }
 }
}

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
 private let worker=SearchWorker()
 private var eligible=[String]()
 @Published var moments=[String:Int]()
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
    else if ok && !self.current.isEmpty{self.find(self.current,self.eligible)}
   }
  }
 }
 func find(_ raw:String,_ ids:[String]){
  eligible=ids
  current=raw
  pending?.cancel()
  revision+=1
  let token=revision,q=raw.trimmingCharacters(in:.whitespacesAndNewlines)
  scores=[:];moments=[:];busy=false;keywords=""
  guard !ids.isEmpty,q.count>=2,!q.hasPrefix("oldest:"),!q.hasPrefix("#") else{return}
  busy=true
  pending=Task{ @MainActor [weak self] in
   try? await Task.sleep(for:.milliseconds(170))
   guard !Task.isCancelled,let self else{return}
   let prompt=String(q.prefix(400))
   let cached=self.expansions[q] ?? ""
   let initial=try? await self.worker.query(prompt,cached,ids)
   guard !Task.isCancelled,token==self.revision else{return}
   self.scores=initial?.scores ?? [:];self.moments=initial?.moments ?? [:]
   self.unavailable=initial==nil;self.keywords=cached
   defer{if self.revision==token{self.busy=false}}
   guard cached.isEmpty,initial != nil,let intent=try? await SearchIntent.interpret(String(q.prefix(300))),
         !Task.isCancelled,token==self.revision else{return}
   let scene=intent.scene.components(separatedBy:":").last?.replacingOccurrences(of:"*",with:"").split(whereSeparator:{$0.isWhitespace}).joined(separator:" ") ?? ""
   guard !scene.isEmpty else{return}
   if self.expansions.count>200{self.expansions.removeAll()}
   self.expansions[q]=scene
   guard let refined=try? await self.worker.query(prompt,scene,ids),!Task.isCancelled,token==self.revision else{return}
   self.scores=refined.scores;self.moments=refined.moments;self.keywords=scene
  }
 }
}
