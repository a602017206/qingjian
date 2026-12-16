import AppKit
import Carbon.HIToolbox

// 另一个进程的原生全屏窗口，关闭时不接触用户已有的窗口。
final class FullScreenHost: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    let folder: URL
    init(_ folder:URL) { self.folder = folder }
    func applicationDidFinishLaunching(_ notification:Notification) {
        window = NSWindow(contentRect:NSRect(x:0,y:0,width:820,height:540),
                          styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
        window.delegate = self
        window.collectionBehavior = [.fullScreenPrimary]
        window.title = "随贴全屏测试"
        window.backgroundColor = .windowBackgroundColor
        let label = NSTextField(labelWithString:"随贴 · 全屏窗口测试")
        label.font = .systemFont(ofSize:24,weight:.medium)
        label.textColor = .secondaryLabelColor
        label.alignment = .center
        label.frame = NSRect(x:0,y:370,width:820,height:44)
        label.autoresizingMask = [.width,.minYMargin]
        window.contentView?.addSubview(label)
        window.center()
        NSApp.activate(ignoringOtherApps:true)
        window.makeKeyAndOrderFront(nil)
        DispatchQueue.main.asyncAfter(deadline:.now()+0.5) { self.window.toggleFullScreen(nil) }
        Timer.scheduledTimer(withTimeInterval:0.2,repeats:true) { _ in
            if getppid() == 1 || FileManager.default.fileExists(atPath:self.folder.appendingPathComponent("stop").path) {
                NSApp.terminate(nil)
            }
        }
    }
    func windowDidEnterFullScreen(_ notification: Notification) {
        try? String(window.windowNumber).write(to:folder.appendingPathComponent("ready"),atomically:true,encoding:.utf8)
    }
}

@main
struct FullScreenTests {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--host" {
            let host = FullScreenHost(URL(fileURLWithPath:CommandLine.arguments[2]))
            app.delegate = host
            withExtendedLifetime(host) { app.run() }
            return
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("suitie-screen-" + UUID().uuidString)
        let pasteboard = NSPasteboard.withUniqueName()
        let history = try History(root:dir)
        var settings = Settings()
        settings.completeIntroduction(record:false,direct:false)
        try history.configure(settings)
        let board = Board(name:"永久",color:0)
        try history.saveBoard(board)
        if CommandLine.arguments.contains("--drag"),let image = NSImage(systemSymbolName:"photo",accessibilityDescription:nil)?.tiffRepresentation {
            try history.insert(Sample(entries:[.values([("public.tiff",image)],"")],source:"测试",bundle:""))
        }
        for text in ["第一条","第二条","第三条"] {
            try history.insert(Sample(entries:[.values([("public.utf8-plain-text",Data(text.utf8))],text)],source:"测试",bundle:""))
        }
        let model = try Model(root:dir,board:pasteboard)
        let delegate = SuitieDelegate { model }
        app.delegate = delegate
        Task { @MainActor in
            func wait(_ ms:Int) async { try? await Task.sleep(nanoseconds:UInt64(ms)*1_000_000) }
            await wait(650)
            model.onDismiss?()
            let child = Process()
            child.executableURL = URL(fileURLWithPath:CommandLine.arguments[0])
            child.arguments = ["--host",dir.path]
            var success = false
            do {
                try child.run()
                let ready = dir.appendingPathComponent("ready")
                for _ in 0..<80 where !FileManager.default.fileExists(atPath:ready.path) { await wait(100) }
                let hostNumber = try String(contentsOf:ready,encoding:.utf8)
                await wait(550)
                var hotKey: EventRef?
                CreateEvent(nil,OSType(kEventClassKeyboard),UInt32(kEventHotKeyPressed),GetCurrentEventTime(),0,&hotKey)
                guard let hotKey else { throw ClipError.unavailable }
                defer { ReleaseEvent(hotKey) }
                @MainActor func overlay() -> Bool {
                    let p = delegate.panel!
                    let ids = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]]
                    let order = ids?.compactMap { $0[kCGWindowNumber as String] as? Int } ?? []
                    let front = NSWorkspace.shared.frontmostApplication?.processIdentifier == child.processIdentifier
                    let above = (order.firstIndex(of:p.windowNumber) ?? Int.max) < (order.firstIndex(of:Int(hostNumber)!) ?? -1)
                    print("全屏进程仍在前台",front,"面板位于全屏窗口上方",above,"当前空间",p.isOnActiveSpace,"面板可接收键盘",p.isKeyWindow)
                    return front && above && p.isOnActiveSpace && p.isKeyWindow && p.isVisible
                }
                guard NSWorkspace.shared.frontmostApplication?.processIdentifier == child.processIdentifier else { throw ClipError.unavailable }
                SendEventToEventTarget(hotKey,GetApplicationEventTarget())
                await wait(800)
                guard overlay() else { throw ClipError.unavailable }
                model.editBoard(adding:model.selected)
                await wait(450)
                guard overlay() else { throw ClipError.unavailable }
                model.back()
                await wait(400)
                guard overlay() else { throw ClipError.unavailable }
                if CommandLine.arguments.contains("--drag") {
                    print("请在两分钟内拖卡片到「永久」，再将另一张拖到「＋」并保存。")
                    fflush(stdout)
                    for _ in 0..<1200 where model.state.boards.count < 2 { await wait(100) }
                    guard model.state.boards.count == 2,model.state.boards.allSatisfy({ b in model.state.clips.contains { $0.boardIDs.contains(b.id) } }) else { throw ClipError.missing }
                    print("已有标签与新标签均收到卡片",model.state.boards.map { b in model.state.clips.filter { $0.boardIDs.contains(b.id) }.count })
                    await wait(2500)
                    guard overlay() else { throw ClipError.unavailable }
                    fflush(stdout)
                }
                SendEventToEventTarget(hotKey,GetApplicationEventTarget())
                await wait(350)
                let focusRestored = NSWorkspace.shared.frontmostApplication?.processIdentifier == child.processIdentifier
                print("面板已收起",!delegate.panel.isVisible,"返回全屏测试程序",focusRestored)
                success = !delegate.panel.isVisible && focusRestored
            } catch { print("全屏测试未通过",error) }
            try? Data().write(to:dir.appendingPathComponent("stop"))
            for _ in 0..<30 where child.isRunning { await wait(100) }
            if child.isRunning { child.terminate() }
            pasteboard.releaseGlobally()
            try? FileManager.default.removeItem(at:dir)
            if !success { exit(1) }
            print("全屏独立进程验证通过")
            NSApp.terminate(nil)
        }
        withExtendedLifetime(delegate) { app.run() }
    }
}
