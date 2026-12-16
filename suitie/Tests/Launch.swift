import AppKit
import Foundation

// 启动最终二进制的首次使用页，不选择开启记录。只向本次创建的子进程发送退出请求。
let home = URL(fileURLWithPath:NSHomeDirectory()).standardizedFileURL
let support = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
precondition(home.lastPathComponent.hasPrefix("suitie-launch-"))
precondition(support.path.hasPrefix(home.path + "/"))
let root = support.appendingPathComponent("Suitie/History")
let binary = home.appendingPathComponent("随贴.app/Contents/MacOS/Suitie")
precondition(!FileManager.default.fileExists(atPath:root.path))
let child = Process()
child.executableURL = binary
try child.run()
let limit = Date().addingTimeInterval(10)
var ready = false
while child.isRunning && Date() < limit {
    RunLoop.current.run(until:Date().addingTimeInterval(0.1))
    if let app = NSRunningApplication(processIdentifier:child.processIdentifier),
       app.bundleIdentifier == "app.suitie.clipboard",app.isFinishedLaunching,
       FileManager.default.fileExists(atPath:root.path) {
        precondition(app.activationPolicy == .regular, "随贴必须显示在程序坞中")
        ready = true
        RunLoop.current.run(until:Date().addingTimeInterval(0.6))
        _ = app.terminate()
        break
    }
}
let deadline = Date().addingTimeInterval(5)
while child.isRunning && Date() < deadline { RunLoop.current.run(until:Date().addingTimeInterval(0.1)) }
if child.isRunning { child.terminate(); fatalError("临时应用未能正常退出") }
precondition(ready && child.terminationStatus == 0)
let files = try FileManager.default.contentsOfDirectory(atPath:root.path)
precondition(files.isEmpty)
print("独立发布包已正常启动和退出，临时用户目录未创建剪贴历史。")
