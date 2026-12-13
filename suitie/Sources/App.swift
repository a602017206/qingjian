import AppKit
import SwiftUI
import Combine
import Carbon.HIToolbox

final class ShelfPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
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
                           styleMask:[.borderless,.fullSizeContentView],backing:.buffered,defer:false)
        panel.title = t("name")
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.transient,.ignoresCycle]
        panel.isMovableByWindowBackground = true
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
        show()
    }

    private func frontmost() -> NSRunningApplication? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        return app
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
        let button = status.button
        let symbol = model.settings.recording ? "clipboard.fill" : "clipboard"
        button?.image = NSImage(systemSymbolName:symbol,accessibilityDescription:t("name"))
        button?.image?.isTemplate = true
        button?.toolTip = t("name") + "  " + model.shortcut + "\n" + t("menuHelp")
        panel.title = t("name")
        let main = NSMenu()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle:t("settings"),action:#selector(openSettings),keyEquivalent:",").target = self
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
        let menu = NSMenu()
        menu.addItem(withTitle:t("show") + "   " + model.shortcut,action:#selector(show),keyEquivalent:"").target = self
        if model.settings.introduced {
            if model.settings.recording {
                menu.addItem(withTitle:t(model.settings.listening ? "pause" : "resume"),action:#selector(pause),keyEquivalent:"").target = self
            }
            menu.addItem(withTitle:t(model.settings.recording ? "stop" : "start"),action:#selector(enable),keyEquivalent:"").target = self
        }
        menu.addItem(withTitle:t("settings"),action:#selector(openSettings),keyEquivalent:"").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle:t("quit"),action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        status.menu = menu
        status.button?.performClick(nil)
        status.menu = nil
    }
    @objc private func pause() { model.togglePause() }
    @objc private func enable() { model.enable(!model.settings.recording) }
    @objc private func openSettings() { show(); if model.settings.introduced { model.page = .settings } }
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
        else if model.page == .organize { size = NSSize(width:540,height:338) }
        else if model.page == .compose { size = NSSize(width:690,height:438) }
        else if model.page == .preview { size = NSSize(width:840,height:568) }
        else if !shelf { size = NSSize(width:594,height:525) }
        else { size = NSSize(width:min(1540,bounds.width-32),height:384) }
        let width = min(bounds.width-20,size.width), height = min(bounds.height-24,size.height)
        let rect = NSRect(x:bounds.midX-width/2,y:shelf ? bounds.minY+12 : bounds.midY-height/2,width:width,height:height)
        panel.level = shelf || model.page == .preview || model.page == .compose ? .floating : .normal
        panel.setFrame(rect.integral,display:true)
    }
    @objc private func show() {
        guard model != nil,!closing else { return }
        if let app = frontmost() {
            target = app
            if model.settings.listening { model.tick(source:app.localizedName ?? "",bundle:app.bundleIdentifier ?? "") }
        }
        returnToken = UUID()
        model.targetName = target?.localizedName ?? ""
        model.page = .history
        model.resetFilters()
        model.sweep()
        layout()
        NSApp.activate(ignoringOtherApps:true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(nil)
    }
    private func dismiss(restoreFocus: Bool = true) {
        panel.orderOut(nil)
        model.page = .history
        model.deleteIDs = nil
        if restoreFocus,model.monitor.board.name == .general,let target,!target.isTerminated { target.activate(options:[]) }
        self.target = nil
        model.targetName = ""
    }
    func applicationDidResignActive(_ notification:Notification) {
        // 离开预览或设置后，之前的输入目标不再可靠，用户仍可手动复制。
        if panel?.isVisible == true {
            target = nil
            model.targetName = ""
        }
    }
    func windowDidResignKey(_ notification:Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self, panel.isVisible,!panel.isKeyWindow,!NSApp.isActive,
                  model.settings.introduced,model.page == .history,model.deleteIDs == nil else { return }
            dismiss(restoreFocus:false)
        }
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows:Bool) -> Bool {
        if model != nil { show() }
        return true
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

    private func handle(_ event:NSEvent) -> Bool {
        guard panel.isKeyWindow,model.deleteIDs == nil,NSApp.modalWindow == nil,panel.attachedSheet == nil else { return false }
        let flags = event.modifierFlags.intersection([.command,.control,.option,.shift])
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let typing = panel.firstResponder is NSTextView
        if event.keyCode == kVK_Escape { model.back(); return true }
        if flags == .command && chars == "w" { dismiss(); return true }
        guard model.settings.introduced,model.page == .history || model.page == .preview else { return false }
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
        if flags == .command && event.keyCode == kVK_Delete {
            if !model.selected.isEmpty { model.deleteIDs = Set(model.selected.map(\.id)) }
            return true
        }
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
        let token = UUID()
        returnToken = token
        dismiss()
        model.message = ""
        guard direct,model.monitor.board.name == .general,let app = recipient,!app.isTerminated,AXIsProcessTrusted() else {
            toast(direct ? "manualPaste" : "copied")
            return
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.18) { [weak self] in
            guard let self,returnToken == token else { return }
            guard model.monitor.board.changeCount == change else { toast("changed"); return }
            guard !app.isTerminated,app.isActive,frontmost()?.processIdentifier == app.processIdentifier,
                  let press = CGEvent(keyboardEventSource:nil,virtualKey:CGKeyCode(kVK_ANSI_V),keyDown:true),
                  let release = CGEvent(keyboardEventSource:nil,virtualKey:CGKeyCode(kVK_ANSI_V),keyDown:false)
            else { toast("noPaste"); return }
            press.flags = .maskCommand
            release.flags = .maskCommand
            press.postToPid(app.processIdentifier)
            release.postToPid(app.processIdentifier)
        }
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
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}
#endif
