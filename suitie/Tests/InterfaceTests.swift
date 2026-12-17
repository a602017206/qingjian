import SwiftUI
import AVKit
import Carbon.HIToolbox

@main
struct InterfaceTests {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.applicationIconImage = NSImage(contentsOfFile:"Resources/suitie.png")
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
        var slow = PasteGate()
        precondition(slow.check(elapsed:0.18,active:false,unsafe:false) == .wait)
        precondition(slow.check(elapsed:0.52,active:true,unsafe:false) == .wait)
        precondition(slow.check(elapsed:0.56,active:true,unsafe:false) == .send)
        precondition(slow.check(elapsed:0.60,active:true,unsafe:false) == .cancel)
        var changed = PasteGate()
        precondition(changed.check(elapsed:0.08,active:true,unsafe:false) == .wait)
        precondition(changed.check(elapsed:0.12,active:true,unsafe:true) == .cancel)
        precondition(changed.check(elapsed:0.16,active:true,unsafe:false) == .cancel)
        var timeout = PasteGate()
        precondition(timeout.check(elapsed:1.3,active:false,unsafe:false) == .cancel)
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
        let firstMenu = delegate.applicationDockMenu(NSApp)!
        precondition(firstMenu.items.first?.title.contains(model.t("show")) == true)
        precondition(firstMenu.item(withTitle:model.t("start")) == nil)
        try snapshot("welcome")
        model.completeIntroduction(record:true,direct:false)
        try await wait(420)
        precondition(model.settings.introduced && !model.settings.direct && model.settings.listening)
        let dockMenu = delegate.applicationDockMenu(NSApp)!
        precondition(dockMenu.item(withTitle:model.t("settings")) != nil)
        precondition(dockMenu.item(withTitle:model.t("pause")) != nil)
        precondition(dockMenu.item(withTitle:model.t("stop")) != nil)
        precondition(dockMenu.item(withTitle:model.t("quit")) == nil)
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
        // 使用具名剪贴板验证真实输出回调，不向其他应用发送按键。
        var outputs = [Bool]()
        let output = model.onOutput
        model.onOutput = { direct,_ in outputs.append(direct) }
        let movie = model.visible[1]
        model.pick(movie.id)
        precondition(outputs.isEmpty)
        model.doubleClick(movie)
        precondition(outputs == [false])
        var preferences = model.settings
        preferences.direct = true
        model.configure(preferences)
        for _ in 0..<40 where model.changing { try await wait(50) }
        for clip in model.visible.prefix(3) {
            model.doubleClick(clip)
            precondition(model.selected.map(\.id) == [clip.id])
        }
        precondition(outputs == [false,true,true,true])
        model.use(direct:false)
        precondition(outputs == [false,true,true,true,false])
        model.onOutput = output
        model.pick(model.visible[0].id)
        let imageProvider = model.beginCardDrag(model.state.clips[2])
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
        let panel = delegate.panel!
        let shelfBehavior = panel.collectionBehavior
        precondition(panel.level == .floating && shelfBehavior.contains([.canJoinAllSpaces,.fullScreenAuxiliary]))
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
        func checkSettings() {
            precondition(model.page == .settings && panel.isVisible)
            precondition(panel.level == .normal && !panel.isFloatingPanel)
            precondition(panel.collectionBehavior.isDisjoint(with:[.canJoinAllSpaces,.canJoinAllApplications,.fullScreenAuxiliary,.transient,.ignoresCycle]))
        }
        // 齿轮和快捷键冲突提示都直接切换页面。
        model.page = .settings
        try await wait(420)
        _ = delegate.applicationShouldHandleReopen(NSApp,hasVisibleWindows:true)
        precondition(model.page == .settings)
        checkSettings()
        try snapshot("settings")
        // 在同一图形会话中验证普通窗口能盖住设置，不操作其他应用。
        let other = NSWindow(contentRect:panel.frame,styleMask:[.titled],backing:.buffered,defer:false)
        other.isReleasedWhenClosed = false
        other.makeKeyAndOrderFront(nil)
        try await wait(120)
        guard let windows = NSWindow.windowNumbers(options:[]),
              let front = windows.firstIndex(of:NSNumber(value:other.windowNumber)),
              let back = windows.firstIndex(of:NSNumber(value:panel.windowNumber)) else { throw ClipError.unavailable }
        precondition(front < back)
        other.close()
        panel.makeKeyAndOrderFront(nil)
        model.back()
        try await wait(180)
        precondition(panel.level == .floating && panel.collectionBehavior == shelfBehavior)
        var new = model.settings
        new.minutes = 90
        new.traditional = true
        new.showsMenuBarIcon = false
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
        _ = delegate.applicationShouldHandleReopen(NSApp,hasVisibleWindows:false)
        precondition(delegate.panel.isVisible && model.page == .history)
        model.onDismiss?()
        let menu = delegate.applicationDockMenu(NSApp)!
        menu.performActionForItem(at:menu.indexOfItem(withTitle:model.t("settings")))
        precondition(delegate.panel.isVisible && model.page == .settings)
        model.onDismiss?()
        precondition(SendEventToEventTarget(hotKey,GetApplicationEventTarget()) == noErr)
        try await wait(180)
        precondition(delegate.panel.isVisible && model.page == .history)
        func key(_ code:Int,_ flags:NSEvent.ModifierFlags = [],repeatKey:Bool = false) -> Bool {
            let e = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:0,
                windowNumber:delegate.panel.windowNumber,context:nil,characters:"",charactersIgnoringModifiers:"",
                isARepeat:repeatKey,keyCode:UInt16(code))!
            return delegate.handle(e)
        }
        func settle() async throws {
            for _ in 0..<60 where model.pending > 0 { try await wait(50) }
            try await wait(220)
            precondition(model.pending == 0)
        }
        model.resetFilters()
        var options = model.settings
        options.traditional = false
        model.configure(options)
        try await settle()
        let original = model.visible
        precondition(key(kVK_ANSI_N,[.command,.shift]) && model.page == .board)
        model.boardDraft.name = "设计素材"
        try await settle()
        try snapshot("new-board")
        model.saveBoard()
        try await settle()
        precondition(model.currentBoard?.name == "设计素材" && model.visible.isEmpty)
        let firstBoard = model.currentBoard!
        for name in ["工作","常驻"] {
            model.editBoard(adding:Array(original.prefix(3)))
            model.boardDraft.name = name
            model.saveBoard()
            try await settle()
        }
        precondition(model.visible.count == 3)
        model.resetFilters()
        model.pick(original[0].id)
        model.pick(original[4].id,range:true)
        try await settle()
        guard let frame = model.boardFrames[.saved(firstBoard.id)],let plus = model.boardFrames[.create] else { throw ClipError.missing }
        model.finishDrag(original[0],at:.zero)
        precondition(model.page == .history && model.pending == 0)
        model.finishDrag(original[0],at:CGPoint(x:frame.midX,y:frame.midY))
        try await settle()
        precondition(model.state.clips.allSatisfy { $0.boardIDs.contains(firstBoard.id) })
        model.finishDrag(original[2],at:CGPoint(x:plus.midX,y:plus.midY))
        precondition(model.page == .board && model.actionClips.count == 5)
        model.back()
        let drag = model.beginCardDrag(original[2])
        precondition(model.dropCards([drag],to:firstBoard))
        try await settle()
        precondition(!model.dropCards([drag],to:firstBoard))
        model.pick(original[3].id)
        let second = model.beginCardDrag(original[1])
        precondition(model.dropCards([second],to:nil))
        try await settle()
        precondition(model.page == .board && model.actionClips.map(\.id) == [original[1].id])
        model.back()
        precondition(model.state.boards.count == 3)
        model.switchTab(.board(firstBoard.id))
        try await settle()
        try snapshot("boards")
        delegate.panel.setContentSize(NSSize(width:850,height:384))
        try await wait(320)
        try snapshot("boards-compact")
        let plusCompact = model.boardFrames[.create]!
        precondition(model.boardZone(at:CGPoint(x:plusCompact.midX,y:plusCompact.midY)) == .create)
        let hidden = model.boardFrames[.saved(model.state.boards.last!.id)]!
        let outside = CGPoint(x:hidden.midX,y:hidden.midY)
        if !model.boardFrames[.strip]!.contains(outside) { precondition(model.boardZone(at:outside) != .saved(model.state.boards.last!.id)) }
        delegate.panel.makeFirstResponder(nil)
        precondition(key(kVK_RightArrow,.command) && model.currentBoard?.name == "工作")
        model.pick(original[2].id)
        model.pick(original[0].id,range:true)
        precondition(model.selection == original.prefix(3).reversed().map(\.id))
        model.pick(original[0].id)
        model.pick(original[1].id,extend:true)
        precondition(key(kVK_Delete))
        try await settle()
        precondition(model.deleteIDs == nil && model.visible.count == 1 && model.state.clips.count == 5)
        precondition(key(kVK_Delete,repeatKey:true) && model.pending == 0)
        precondition(key(kVK_LeftArrow,.command) && model.visible.count == 5)
        model.searchToken += 1
        try await settle()
        precondition(delegate.panel.firstResponder is NSTextView)
        precondition(!key(kVK_Delete) && model.pending == 0)
        model.resetFilters()
        delegate.panel.makeFirstResponder(nil)
        try await settle()
        precondition(key(kVK_Delete))
        try await settle()
        precondition(model.visible.count == 4 && model.state.clips.count == 5)
        model.switchTab(.board(firstBoard.id))
        precondition(model.visible.count == 5)
        print("永久标签、键盘切换、无确认多选删除、搜索框退格保护均通过。")
        // 菜单和 ⌘, 共用入口：返回时就应是普通窗口，不能先显示浮动历史页。
        guard let settingsMenu = NSApp.mainMenu?.items.first?.submenu,
              let index = settingsMenu.items.firstIndex(where:{ $0.keyEquivalent == "," }) else { throw ClipError.unavailable }
        settingsMenu.performActionForItem(at:index)
        checkSettings()
        // 用独立剪贴板验证面板可搜索图片，并通过原快捷键打开文字编辑器。
        model.back()
        model.resetFilters()
        var imageOptions = model.settings
        imageOptions.indexesImageText = true
        model.configure(imageOptions)
        try await settle()
        let ocrImage = NSPasteboardItem()
        ocrImage.setData(sample.tiffRepresentation!,forType:.tiff)
        board.clearContents()
        precondition(board.writeObjects([ocrImage]))
        model.collect(source:"测试截图",bundle:"test.suitie.interface")
        try await collected(6)
        model.query = "meeting notes"
        for _ in 0..<80 where model.visible.isEmpty { try await wait(75) }
        precondition(model.visible.count == 1 && model.visible[0].kind == .image)
        try snapshot("image-search")
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(nil)
        let edit = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:.command,timestamp:0,
            windowNumber:panel.windowNumber,context:nil,characters:"e",charactersIgnoringModifiers:"e",
            isARepeat:false,keyCode:UInt16(kVK_ANSI_E))!
        precondition(delegate.handle(edit) && model.page == .compose)
        try await wait(420)
        try snapshot("image-text")
    }
}
