import SwiftUI
import AVKit
import Carbon.HIToolbox

@main
struct InterfaceTests {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let board = NSPasteboard.withUniqueName()
        let fixture = URL(fileURLWithPath:CommandLine.arguments[1]).absoluteURL
        let images = URL(fileURLWithPath:CommandLine.arguments[2],isDirectory:true)
        try FileManager.default.createDirectory(at:images,withIntermediateDirectories:true)
        let model = try Model(root:root,board:board)
        let delegate = SuitieDelegate { model }
        app.delegate = delegate
        Task { @MainActor in
            do {
                try await exercise(delegate,model,board,fixture,images)
                board.releaseGlobally()
                try FileManager.default.removeItem(at:root)
                print("原生面板验证通过。已检查首次开启、定时读取、筛选、多选、视频预览、独立设置和复制。")
                NSApp.terminate(nil)
            } catch {
                print(error)
                exit(1)
            }
        }
        withExtendedLifetime(delegate) { app.run() }
    }
    @MainActor static func exercise(_ delegate:SuitieDelegate,_ model:Model,_ board:NSPasteboard,_ fixture:URL,_ images:URL) async throws {
        func wait(_ ms:Int) async throws { try await Task.sleep(nanoseconds:UInt64(ms)*1_000_000) }
        func collected(_ count:Int) async throws {
            for _ in 0..<40 where model.state.clips.count < count { try await wait(100) }
            let info = "\(model.state.clips.map(\.kind)) - \(model.message) - \(model.pending)\n"
            FileHandle.standardError.write(Data(info.utf8))
            guard model.state.clips.count == count else { throw ClipError.unavailable }
        }
        func snapshot(_ name:String) throws {
            let panel = delegate.panel!
            let view = panel.contentView!
            view.layoutSubtreeIfNeeded()
            let rect = view.bounds
            let pixels = view.bitmapImageRepForCachingDisplay(in:rect)!
            view.cacheDisplay(in:rect,to:pixels)
            print(name,rect,panel.isVisible,panel.isKeyWindow,String(describing:type(of:panel.firstResponder as AnyObject)))
            let data = pixels.representation(using:.png,properties:[:])!
            try data.write(to:images.appendingPathComponent(name+".png"))
        }
        try await wait(480)
        precondition(!model.settings.recording && model.state.clips.isEmpty)
        try snapshot("welcome")
        model.completeIntroduction(record:true,direct:false)
        try await wait(420)
        precondition(model.settings.introduced && !model.settings.direct && model.settings.listening)
        board.clearContents()
        board.setString("https://developer.apple.com/design/",forType:.string)
        try await collected(1)
        precondition(model.state.clips.first?.kind == .link)
        let doc = fixture.deletingLastPathComponent().appendingPathComponent("周报.txt")
        try Data("每周记录".utf8).write(to:doc)
        board.clearContents()
        precondition(board.writeObjects([doc as NSURL]) && board.string(forType:.fileURL) == doc.absoluteString)
        try await collected(2)
        let frame = try await AVAssetImageGenerator(asset:AVURLAsset(url:fixture)).image(at:.zero)
        let png = NSBitmapImageRep(cgImage:frame.image).representation(using:.png,properties:[:])!
        board.clearContents()
        board.setData(png,forType:.png)
        try await collected(3)
        board.clearContents()
        precondition(board.writeObjects([fixture as NSURL]) && board.string(forType:.fileURL) == fixture.absoluteString)
        try await collected(4)
        board.clearContents()
        board.setString("本周安排\n周三整理录屏和演示视频，周五同步设计稿。",forType:.string)
        try await collected(5)
        precondition(model.state.clips.map(\.kind) == [.text,.video,.image,.file,.link])
        let imageProvider = model.state.clips[2].dragItem(model.root)
        precondition(imageProvider.hasItemConformingToTypeIdentifier("public.image"))
        let received:Data? = await withCheckedContinuation { continuation in
            _ = imageProvider.loadDataRepresentation(forTypeIdentifier:"public.png") { data,_ in continuation.resume(returning:data) }
        }
        precondition(received == png)
        let videoProvider = model.state.clips[1].dragItem(model.root)
        precondition(videoProvider.hasItemConformingToTypeIdentifier("public.file-url"))
        precondition(videoProvider.suggestedName == fixture.lastPathComponent)
        model.togglePin([model.state.clips[0]])
        try await wait(300)
        try snapshot("history")
        model.move(1)
        precondition(model.selected[0].kind == .video)
        model.page = .preview
        try await wait(630)
        func findPlayer(_ view:NSView) -> AVPlayer? {
            if let av = view as? AVPlayerView { return av.player }
            for child in view.subviews { if let av = findPlayer(child) { return av } }
            return nil
        }
        guard let player = findPlayer(delegate.panel.contentView!) else { throw ClipError.unsupported }
        player.isMuted = true
        player.play()
        try await wait(460)
        precondition(player.currentTime().seconds > 0)
        player.pause()
        try snapshot("video")
        model.back()
        model.pick(model.visible[2].id,extend:true)
        precondition(model.selected.count == 2)
        model.query = "周三"
        try await wait(200)
        precondition(model.selected.first?.kind == .text && model.visible.count == 1)
        model.startAction(.organize,model.selected)
        try await wait(160)
        try snapshot("organize")
        model.organize(alias:"演示清单",group:"工作")
        try await wait(350)
        precondition(model.group == "工作" && model.visible.first?.alias == "演示清单")
        model.resetFilters()
        model.query = "演示清单"
        precondition(model.visible.count == 1)
        model.startAction(.compose,model.selected)
        try await wait(390)
        try snapshot("compose")
        model.back()
        let sample = NSImage(size:NSSize(width:820,height:200))
        sample.lockFocus()
        NSColor.white.setFill()
        NSRect(x:0,y:0,width:820,height:200).fill()
        ("MEETING NOTES" as NSString).draw(at:NSPoint(x:40,y:60),withAttributes:[.font:NSFont.systemFont(ofSize:72),.foregroundColor:NSColor.black])
        sample.unlockFocus()
        let file = images.appendingPathComponent("ocr.tiff")
        try sample.tiffRepresentation!.write(to:file)
        let read = try Extract.recognize(file)
        precondition(read.localizedCaseInsensitiveContains("MEETING"))
        model.page = .settings
        try await wait(420)
        try snapshot("settings")
        model.back()
        var new = model.settings
        new.minutes = 90
        new.traditional = true
        model.configure(new)
        try await wait(260)
        precondition(model.settings.minutes == 90 && model.t("name") == "隨貼")
        model.use(direct:false)
        precondition(board.string(forType:.string)?.hasPrefix("本周安排") == true)
        try await wait(410)
        precondition(model.state.clips.count == 5)
        // 直接投递到本测试应用内部的 Carbon 路由，不注册全局组合键，不模拟系统按键。
        var hotKey: EventRef?
        precondition(CreateEvent(nil,OSType(kEventClassKeyboard),UInt32(kEventHotKeyPressed),
                                 GetCurrentEventTime(),0,&hotKey) == noErr)
        guard let hotKey else { throw ClipError.unavailable }
        defer { ReleaseEvent(hotKey) }
        precondition(!delegate.panel.isVisible)
        precondition(SendEventToEventTarget(hotKey,GetApplicationEventTarget()) == noErr)
        try await wait(180)
        precondition(delegate.panel.isVisible && model.page == .history)
    }
}
