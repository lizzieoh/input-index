import Foundation

enum Runtime {
 static let python=FileManager.default.homeDirectoryForCurrentUser
  .appendingPathComponent("Library/Application Support/Input Index/runtime/bin/python3")
 static var ready:Bool {
  FileManager.default.isExecutableFile(atPath:python.path) &&
  FileManager.default.isExecutableFile(atPath:"/opt/homebrew/bin/ffmpeg")
 }
}
