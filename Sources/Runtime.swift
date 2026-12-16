import Foundation
import AppKit

enum Runtime {
 static let resources=Bundle.main.resourceURL!
 static let bin=resources.appendingPathComponent("Runtime/bin")
 static let python=bin.appendingPathComponent("python3.12")
 static let ffmpeg=bin.appendingPathComponent("ffmpeg")
 static var ready:Bool {
  ["python3.12","ffmpeg","ffprobe","node"].allSatisfy {
   FileManager.default.isExecutableFile(atPath:bin.appendingPathComponent($0).path)
  }
 }
 static func bookmark(){
  let page=resources.appendingPathComponent("Chrome.html")
  if let chrome=NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.google.Chrome"){
   NSWorkspace.shared.open([page],withApplicationAt:chrome,configuration:NSWorkspace.OpenConfiguration(),completionHandler:nil)
  }else{NSWorkspace.shared.open(page)}
 }
 static func connect() throws {
  let host=libraryName=="Clippings" ? "studio.lizzie.clippings":"app.inputindex.chrome"
  let dir=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Google/Chrome/NativeMessagingHosts")
  let id=try String(contentsOf:resources.appendingPathComponent("extension-id.txt"),encoding:.utf8).trimmingCharacters(in:.whitespacesAndNewlines)
  guard id.range(of:"^[a-p]{32}$",options:.regularExpression) != nil else{throw CocoaError(.fileReadCorruptFile)}
  let config:[String:Any]=["name":host,"description":"Input Index for Chrome","type":"stdio","path":resources.appendingPathComponent("chrome-bridge").path,"allowed_origins":["chrome-extension://"+id+"/"]]
  try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
  try JSONSerialization.data(withJSONObject:config).write(to:dir.appendingPathComponent(host+".json"),options:.atomic)
 }
}
