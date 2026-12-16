import AppKit
import SwiftUI
import Combine
import Carbon.HIToolbox

final class ShelfPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    // 面板在目标应用的空间内接收按键，不把当前桌面切换到随贴。
    static let spaces:NSWindow.CollectionBehavior = [.canJoinAllSpaces,.canJoinAllApplications,.fullScreenAuxiliary,.transient,.ignoresCycle]
}

// 只重试焦点检查，绝不重复发送按键。等待两次连续的前台确认。
struct PasteGate {
    enum Decision { case wait, send, cancel }
    private var ready = false
    private var finished = false
    mutating func check(elapsed:TimeInterval, active:Bool, unsafe:Bool) -> Decision {
        guard !finished, !unsafe, elapsed < 1.2 else {
            finished = true
            return .cancel
        }
        if active && ready { finished = true; return .send }
        ready = active
        return .wait
    }
}

final class SuitieDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private(set) var model: Model!
    private(set) var panel: ShelfPanel!
    private let load: () throws -> Model

    init(load: @escaping () throws -> Model) {
        self.load = load
        super.init()
    }
    private var status: NSStatusItem!
    private var target: NSRunningApplication?
    private var targetWindow: AXUIElement?
    private var previousApp: (app:NSRunningApplication,time:TimeInterval)?
    private var key: EventHotKeyRef?
    private var keyIndex = -1
    private var handler: EventHandlerRef?
    private var localKeys: Any?
    private var subscriptions = Set<AnyCancellable>()
    private var notice: NSPanel?
    private var closing = false
    private var returnToken = UUID()
    private var t: (String) -> String { model.t }

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            model = try load()
        } catch {
            let alert = NSAlert()
            alert.messageText = Words.get("name")
            alert.informativeText = Words.get("storage") + "\n" + error.localizedDescription
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        panel = ShelfPanel(contentRect:NSRect(x:0,y:0,width:940,height:380),
                           styleMask:[.borderless,.fullSizeContentView,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.title = t("name")
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = ShelfPanel.spaces
        panel.isFloatingPanel = true
        panel.isMovableByWindowBackground = false
        panel.delegate = self
        let hosting = NSHostingView(rootView:MainView(model:model).clipShape(RoundedRectangle(cornerRadius:19,style:.continuous)))
        hosting.sizingOptions = []
        panel.contentView = hosting
        status = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        if let button = status.button {
            button.sendAction(on:[.leftMouseUp,.rightMouseUp])
            button.target = self
            button.action = #selector(clickStatus)
        }
        model.onSettings = { [weak self] in self?.updateConfiguration() }
        model.onQuit = { NSApp.terminate(nil) }
        model.onManual = { [weak self] in
            guard let self else { return }
            let app = frontmost() ?? target
            model.collect(source:app?.localizedName ?? "",bundle:app?.bundleIdentifier ?? "",manual:true)
        }
        model.onDismiss = { [weak self] in self?.dismiss() }
        model.onOutput = { [weak self] direct,change in self?.output(direct,change:change) }
        model.$page.combineLatest(model.$state.map(\.settings.introduced).removeDuplicates())
            .receive(on:RunLoop.main).sink { [weak self] _ in
                guard let self, panel.isVisible else { return }
                layout()
            }.store(in:&subscriptions)
        var spec = EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(),{ _,_,context -> OSStatus in
            guard let context else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<SuitieDelegate>.fromOpaque(context).takeUnretainedValue()
            owner.toggle()
            return noErr
        },1,&spec,Unmanaged.passUnretained(self).toOpaque(),&handler)
        updateConfiguration()
        localKeys = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            self?.handle(event) == true ? nil : event
        }
        let watcher = Timer(timeInterval:0.32,repeats:true) { [weak self] _ in
            guard let self,!closing,model.settings.recording else { return }
            let app = frontmost()
            model.tick(source:app?.localizedName ?? NSRunningApplication.current.localizedName ?? "",
                       bundle:app?.bundleIdentifier ?? Bundle.main.bundleIdentifier ?? "")
        }
        RunLoop.main.add(watcher,forMode:.common)
        let cleanup = Timer(timeInterval:10,repeats:true) { [weak self] _ in
            if let self,!closing { model.sweep() }
        }
        RunLoop.main.add(cleanup,forMode:.common)
        NSWorkspace.shared.notificationCenter.publisher(for:NSWorkspace.didWakeNotification)
            .receive(on:RunLoop.main).sink { [weak self] _ in self?.model.sweep() }.store(in:&subscriptions)
        // 点程序坞时系统可能先激活随贴，再发送重新打开事件。
        // 只保留刚刚离开前台的进程，不读取其他应用的窗口内容。
        NSWorkspace.shared.notificationCenter.publisher(for:NSWorkspace.didDeactivateApplicationNotification)
            .sink { [weak self] notification in
                guard let self else { return }
                previousApp = nil
                guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      app.activationPolicy == .regular,
                      app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
                previousApp = (app,ProcessInfo.processInfo.systemUptime)
            }.store(in:&subscriptions)
        show()
    }

    private func frontmost() -> NSRunningApplication? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        return app
    }
    // 仅比较窗口标识，不读取输入框文本或选区。
    private func focusedWindow(_ app:NSRunningApplication) -> AXUIElement? {
        let owner = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(owner,0.08)
        var value:CFTypeRef?
        guard AXUIElementCopyAttributeValue(owner,kAXFocusedWindowAttribute as CFString,&value) == .success,
              let value,CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }
    private func updateConfiguration() {
        let next = model.settings.shortcut
        if model.monitor.board.name == .general && (keyIndex != next || key == nil) {
            if let key { UnregisterEventHotKey(key); self.key = nil }
            let mods = [cmdKey | shiftKey, cmdKey | optionKey, controlKey | optionKey, shiftKey | optionKey | cmdKey]
            let identity = EventHotKeyID(signature:0x53554954,id:1)
            let code = RegisterEventHotKey(UInt32(kVK_ANSI_V),UInt32(mods[next]),identity,GetApplicationEventTarget(),0,&key)
            model.keyUnavailable = code != noErr || handler == nil
            keyIndex = next
        }
        status.isVisible = model.settings.showsMenuBarIcon
        let button = status.button
        let symbol = model.settings.recording ? "clipboard.fill" : "clipboard"
        button?.image = NSImage(systemSymbolName:symbol,accessibilityDescription:t("name"))
        button?.image?.isTemplate = true
        button?.toolTip = t("name") + "  " + model.shortcut + "\n" + t("menuHelp")
        panel.title = t("name")
        let main = NSMenu()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle:t("show"),action:#selector(show),keyEquivalent:"").target = self
        appMenu.addItem(withTitle:t("settings"),action:#selector(openSettings),keyEquivalent:",").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle:t("quit"),action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        main.addItem(NSMenuItem())
        main.items[0].submenu = appMenu
        let edit = NSMenu(title:t("edit"))
        for (label,selector,code) in [("undo",Selector(("undo:")),"z"),("cut",#selector(NSText.cut(_:)),"x"),
                                      ("copy",#selector(NSText.copy(_:)),"c"),("paste",#selector(NSText.paste(_:)),"v"),
                                      ("selectAll",#selector(NSText.selectAll(_:)),"a")] {
            edit.addItem(withTitle:t(label),action:selector,keyEquivalent:code)
        }
        main.addItem(NSMenuItem())
        main.items[1].submenu = edit
        NSApp.mainMenu = main
    }

    @objc private func clickStatus() {
        guard NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true else {
            toggle(); return
        }
        let menu = actionsMenu()
        menu.addItem(.separator())
        menu.addItem(withTitle:t("quit"),action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        status.menu = menu
        status.button?.performClick(nil)
        status.menu = nil
    }
    func applicationDockMenu(_ sender:NSApplication) -> NSMenu? {
        guard model != nil,!closing else { return nil }
        // 程序坞会提供系统的退出和隐藏命令。
        return actionsMenu()
    }
    private func actionsMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle:t("show") + "   " + model.shortcut,action:#selector(show),keyEquivalent:"").target = self
        if model.settings.introduced {
            menu.addItem(withTitle:t("settings"),action:#selector(openSettings),keyEquivalent:"").target = self
            menu.addItem(.separator())
            if model.settings.recording {
                menu.addItem(withTitle:t(model.settings.listening ? "pause" : "resume"),action:#selector(pause),keyEquivalent:"").target = self
            }
            menu.addItem(withTitle:t(model.settings.recording ? "stop" : "start"),action:#selector(enable),keyEquivalent:"").target = self
        }
        return menu
    }
    @objc private func pause() { model.togglePause() }
    @objc private func enable() { model.enable(!model.settings.recording) }
    @objc private func openSettings() { present(.settings) }
    private func toggle() {
        if panel.isVisible && panel.isKeyWindow { dismiss() } else { show() }
    }
    private var screen: NSRect {
        (NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation,$0.frame,false) } ?? NSScreen.main)?.visibleFrame ??
        NSRect(x:0,y:0,width:1200,height:800)
    }
    private func layout() {
        let bounds = screen
        let shelf = model.page == .history && model.settings.introduced
        let size: NSSize
        if model.page == .settings { size = NSSize(width:680,height:646) }
        else if model.page == .board || model.page == .rename { size = NSSize(width:460,height:278) }
        else if model.page == .organize { size = NSSize(width:540,height:338) }
        else if model.page == .compose { size = NSSize(width:690,height:438) }
        else if model.page == .preview { size = NSSize(width:840,height:568) }
        else if !shelf { size = NSSize(width:594,height:525) }
        else { size = NSSize(width:min(1540,bounds.width-32),height:384) }
        let width = min(bounds.width-20,size.width), height = min(bounds.height-24,size.height)
        let rect = NSRect(x:bounds.midX-width/2,y:shelf ? bounds.minY+12 : bounds.midY-height/2,width:width,height:height)
        // 设置和剪贴板共用面板。仅降低层级不会清除跨桌面和全屏辅助行为。
        if model.page == .settings {
            panel.isFloatingPanel = false
            panel.level = .normal
            panel.collectionBehavior = [.managed,.participatesInCycle,.fullScreenNone]
        } else {
            panel.isFloatingPanel = true
            panel.level = .floating
            panel.collectionBehavior = ShelfPanel.spaces
        }
        panel.setFrame(rect.integral,display:true)
    }
    @objc private func show() { present(.history) }
    private func present(_ page:Page) {
        guard model != nil,!closing else { return }
        var source = frontmost()
        if source == nil,NSApp.isActive,!panel.isVisible,let previousApp,
           ProcessInfo.processInfo.systemUptime - previousApp.time < 1,!previousApp.app.isTerminated {
            source = previousApp.app
        }
        previousApp = nil
        if let app = source {
            target = app
            targetWindow = model.monitor.board.name == .general && model.settings.direct && AXIsProcessTrusted()
                ? focusedWindow(app) : nil
            if model.settings.listening { model.tick(source:app.localizedName ?? "",bundle:app.bundleIdentifier ?? "") }
        }
        returnToken = UUID()
        model.targetName = target?.localizedName ?? ""
        model.page = model.settings.introduced ? page : .history
        model.resetFilters()
        model.sweep()
        layout()
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(nil)
    }
    private func dismiss(restoreFocus: Bool = true) {
        model.cancelCardDrag()
        panel.orderOut(nil)
        model.page = .history
        model.deleteIDs = nil
        model.deletingBoard = nil
        if restoreFocus,model.monitor.board.name == .general,let target,!target.isTerminated,!target.isActive { target.activate(options:[]) }
        self.target = nil
        targetWindow = nil
        model.targetName = ""
    }
    func applicationDidResignActive(_ notification:Notification) {
        // 离开预览或设置后，之前的输入目标不再可靠，用户仍可手动复制。
        if panel?.isVisible == true {
            // 让出前台但不关闭设置，保留尚未保存的修改。
            if model.page == .settings, panel.attachedSheet == nil { panel.orderBack(nil) }
            target = nil
            targetWindow = nil
            model.targetName = ""
        }
    }
    func windowDidResignKey(_ notification:Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self, panel.isVisible,!panel.isKeyWindow,!NSApp.isActive,
                  model.settings.introduced,model.page == .history,model.deleteIDs == nil,model.deletingBoard == nil else { return }
            dismiss(restoreFocus:false)
        }
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows:Bool) -> Bool {
        guard model != nil,!closing else { return false }
        if panel.isVisible {
            // 重复点击程序坞不丢弃设置草稿、搜索词或编辑内容。
            layout()
            panel.makeKeyAndOrderFront(nil)
        } else { show() }
        return false
    }
    func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply {
        guard let model,model.pending > 0 else { return .terminateNow }
        closing = true
        model.notify("waiting")
        model.$pending.filter { $0 == 0 }.first().receive(on:RunLoop.main).sink { _ in
            NSApp.reply(toApplicationShouldTerminate:true)
        }.store(in:&subscriptions)
        return .terminateLater
    }
    func applicationWillTerminate(_ notification:Notification) {
        if let key { UnregisterEventHotKey(key) }
        if let handler { RemoveEventHandler(handler) }
        if let localKeys { NSEvent.removeMonitor(localKeys) }
    }

    func handle(_ event:NSEvent) -> Bool {
        guard panel.isKeyWindow,model.deleteIDs == nil,model.deletingBoard == nil,NSApp.modalWindow == nil,panel.attachedSheet == nil else { return false }
        let flags = event.modifierFlags.intersection([.command,.control,.option,.shift])
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let typing = panel.firstResponder is NSTextView
        if event.keyCode == kVK_Escape { model.back(); return true }
        if flags == .command && chars == "w" { dismiss(); return true }
        guard model.settings.introduced,model.page == .history || model.page == .preview else { return false }
        if !typing && (event.keyCode == kVK_Delete || event.keyCode == kVK_ForwardDelete) &&
           (flags.isEmpty || flags == .command) {
            if !event.isARepeat { model.remove(Set(model.selected.map(\.id))) }
            return true
        }
        if model.page == .history {
            if flags == [.command,.shift] && event.keyCode == kVK_ANSI_N { model.editBoard(); return true }
            if !typing && flags == .command {
                switch Int(event.keyCode) {
                case kVK_LeftArrow: model.cycle(-1); return true
                case kVK_RightArrow: model.cycle(1); return true
                default: break
                }
                if chars == "r",model.selected.count == 1 { model.startAction(.rename,model.selected); return true }
            }
            if flags == .shift && event.keyCode == kVK_Return && !model.selected.isEmpty &&
                model.selected.allSatisfy({ !$0.text.isEmpty }) { model.use(plain:true); return true }
        }
        if flags == .command && chars == "f" { model.page = .history; model.searchToken += 1; return true }
        if flags == .command,let i = Int(chars),(1...9).contains(i),model.visible.count >= i {
            model.use([model.visible[i-1]]); return true
        }
        guard !typing else { return false }
        if flags == .command && chars == "c" { model.use(direct:false); return true }
        if flags == .command && chars == "e", !model.selected.isEmpty {
            if model.selected.canCompose { model.startAction(.compose,model.selected) }
            else { model.notify("unsupported") }
            return true
        }
        if flags == [.shift,.command] && chars == "c" { model.use(plain:true,direct:false); return true }
        if flags == .command && chars == "p" { model.togglePin(model.selected); return true }
        guard flags.isEmpty else { return false }
        switch Int(event.keyCode) {
        case kVK_LeftArrow: model.move(-1)
        case kVK_RightArrow: model.move(1)
        case kVK_Space:
            guard let first = model.selected.first else { return false }
            model.pick(first.id)
            model.page = model.page == .preview ? .history : .preview
        case kVK_Return,kVK_ANSI_KeypadEnter: model.use()
        default: return false
        }
        return true
    }

    private func toast(_ key:String) {
        let text = NSTextField(labelWithString:t(key))
        text.font = .systemFont(ofSize:14,weight:.medium)
        text.sizeToFit()
        let rect = NSRect(x:screen.midX-(text.frame.width+38)/2,y:screen.minY+48,width:text.frame.width+38,height:44)
        let info = NSPanel(contentRect:rect,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        info.isOpaque = false
        info.backgroundColor = .clear
        info.ignoresMouseEvents = true
        info.level = .statusBar
        info.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
        info.contentView = NSHostingView(rootView:Text(t(key)).font(.system(size:14,weight:.medium)).frame(maxWidth:.infinity,maxHeight:.infinity).background(.regularMaterial,in:Capsule()))
        notice?.orderOut(nil)
        notice = info
        info.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline:.now()+2.4) { [weak self,weak info] in
            info?.orderOut(nil)
            if self?.notice === info { self?.notice = nil }
        }
    }
    // 只在用户选中项目并明确执行粘贴后投递。切换目标或粘贴板发生变化就放弃按键。
    private func output(_ direct:Bool,change:Int) {
        let recipient = target
        let window = targetWindow
        let token = UUID()
        returnToken = token
        dismiss()
        model.message = ""
        guard direct,model.monitor.board.name == .general else { toast("copied"); return }
        guard let app = recipient,!app.isTerminated else { toast("missingTarget"); return }
        guard AXIsProcessTrusted() else { toast("missingAccess"); return }
        let start = ProcessInfo.processInfo.systemUptime
        var gate = PasteGate()
        func checkFocus() {
            guard returnToken == token,!panel.isVisible,!closing else { return }
            guard model.monitor.board.changeCount == change else { toast("changed"); return }
            let front = frontmost()
            let active = app.isActive && front?.processIdentifier == app.processIdentifier
            let current = active && window != nil ? focusedWindow(app) : nil
            let changedWindow = current != nil && window != nil && !CFEqual(current,window)
            let differentApp = front != nil && front?.processIdentifier != app.processIdentifier
            switch gate.check(elapsed:ProcessInfo.processInfo.systemUptime-start,
                              active:active && (window == nil || current != nil),
                              unsafe:app.isTerminated || differentApp || changedWindow) {
            case .wait:
                DispatchQueue.main.asyncAfter(deadline:.now()+0.04) { checkFocus() }
                return
            case .cancel: toast("noPaste"); return
            case .send: break
            }
            guard AXIsProcessTrusted(),model.monitor.board.changeCount == change,
                  app.isActive,frontmost()?.processIdentifier == app.processIdentifier,
                  let press = CGEvent(keyboardEventSource:nil,virtualKey:CGKeyCode(kVK_ANSI_V),keyDown:true),
                  let release = CGEvent(keyboardEventSource:nil,virtualKey:CGKeyCode(kVK_ANSI_V),keyDown:false)
            else { toast("noPaste"); return }
            press.flags = .maskCommand
            release.flags = .maskCommand
            press.postToPid(app.processIdentifier)
            release.postToPid(app.processIdentifier)
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.06) { checkFocus() }
    }
}

#if !SUITIE_TEST
@main
struct Suitie {
    static func main() {
        let app = NSApplication.shared
        let delegate = SuitieDelegate {
            let root = try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
                .appendingPathComponent("Suitie/History",isDirectory:true)
            return try Model(root:root,board:.general)
        }
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }
}
#endif
