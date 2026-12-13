import AppKit
import AVKit
import CryptoKit

// 单独编译为另一个应用。只在标准「编辑 → 粘贴」收到真实的 ⌘V 时核对已登记的测试内容。
final class PasteReceiver: NSObject, NSApplicationDelegate {
    private let panel = NSWindow(contentRect:NSRect(x:0,y:0,width:720,height:460),
                                 styleMask:[.titled,.closable,.miniaturizable],backing:.buffered,defer:false)
    private let status = NSTextField(labelWithString:"准备接收")
    private let results = NSTextField(wrappingLabelWithString:"")
    private let photo = NSImageView()
    private let player = AVPlayerView()
    private let field = NSTextField(labelWithString:"")
    private var hashes = [String:String]()
    private var checks = [String:String]()
    private var snapshot: [NSPasteboardItem]?
    private var lastSample: Int?
    private var prepared = false
    private let board = NSPasteboard.general
    private let tag = NSPasteboard.PasteboardType("app.suitie.history-output")
    private func setupMenu(){
        let main = NSMenu()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle:"退出接收台",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        main.addItem(NSMenuItem())
        main.items[0].submenu=appMenu
        let menu = NSMenu(title:"编辑")
        menu.addItem(withTitle:"粘贴",action:#selector(pasteSample),keyEquivalent:"v").target=self
        main.addItem(NSMenuItem())
        main.items[1].submenu=menu
        NSApp.mainMenu=main
    }
    func applicationDidFinishLaunching(_ notification:Notification) {
        setupMenu()
        let file = Bundle.main.url(forResource:"digests",withExtension:"txt")!
        for line in try! String(contentsOf:file).split(separator:"\n") {
            let columns=line.split(separator:" ")
            hashes[String(columns[0])]=String(columns[2])
        }
        let page=panel.contentView!
        panel.title="随贴实测接收台"
        panel.isReleasedWhenClosed=false
        func place(_ view:NSView,_ x:CGFloat,_ y:CGFloat,_ width:CGFloat,_ height:CGFloat){
            view.frame=NSRect(x:x,y:y,width:width,height:height)
            page.addSubview(view)
        }
        let header=NSTextField(labelWithString:"跨应用粘贴验证")
        header.font = .systemFont(ofSize:23,weight:.bold)
        place(header,23,398,214,36)
        if let pageURL=Bundle.main.url(forResource:"Receive",withExtension:"html") {
            let link=NSTextField(labelWithAttributedString:NSAttributedString(
                string:"浏览器测试页 ↗",attributes:[.link:pageURL,.font:NSFont.systemFont(ofSize:14)]))
            link.isSelectable=true
            link.allowsEditingTextAttributes=true
            place(link,259,402,152,24)
        }
        place(NSButton(title:"准备接收",target:self,action:#selector(prepare)),424,398,120,36)
        place(NSButton(title:"还原并结束",target:self,action:#selector(finish)),546,398,148,36)
        status.font = .systemFont(ofSize:14,weight:.medium)
        place(status,24,362,672,26)
        results.font = .monospacedSystemFont(ofSize:14,weight:.regular)
        place(results,24,272,672,80)
        field.font = .systemFont(ofSize:18,weight:.medium)
        place(field,24,228,672,32)
        place(photo,24,26,326,184)
        photo.imageScaling = .scaleProportionallyUpOrDown
        player.controlsStyle = .inline
        place(player,366,26,326,184)
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        draw()
    }
    private func draw(){
        results.stringValue=[("text","文字"),("png","图片"),("mp4","视频")].map { key,title in
            title + "    " + (checks[key] ?? "等待直接粘贴")
        }.joined(separator:"\n")
    }
    @objc private func prepare(){
        // 仅为恢复系统剪贴板保留内存快照，不将内容展示、打印或写入测试文件。
        if !prepared {
            let version = board.changeCount
            let source = board.pasteboardItems ?? []
            var backup=[NSPasteboardItem]()
            var size=0
            for item in source {
                let copy=NSPasteboardItem()
                if item.types.contains(where:{$0.rawValue.contains("Concealed") || $0.rawValue.contains("Transient")}) {
                    status.stringValue="当前内容有保密标记，请先妥善保存，再复制普通内容。";return
                }
                for type in item.types {
                    guard let bytes=item.data(forType:type),bytes.count<=64*1024*1024-size,
                          copy.setData(bytes,forType:type) else { status.stringValue="当前内容无法完整备份，已暂停测试。";return }
                    size+=bytes.count
                }
                backup.append(copy)
            }
            guard version==board.changeCount else { status.stringValue="剪贴板发生变化，请重新准备。";return }
            snapshot=backup
            prepared=true
        }
        NSApp.activate(ignoringOtherApps:true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(nil)
        status.stringValue="正在等待随贴发送 ⌘V · 只接收本机样本"
    }
    @objc private func pasteSample() {
        guard prepared,let evt=NSApp.currentEvent,evt.type == .keyDown,evt.keyCode == 9,
              evt.modifierFlags.contains(.command),board.string(forType:tag)=="1" else {
            status.stringValue="未收到带随贴标记的 ⌘V，未计为通过。";return
        }
        let version=board.changeCount
        var url:URL?
        let kind:String,bytes:Data
        if let png=board.data(forType:.png) { kind="png";bytes=png }
        else if let value=board.string(forType:.fileURL),let file=URL(string:value),file.isFileURL,
                file.lastPathComponent=="随贴视频.mp4",let data=try? Data(contentsOf:file) {
            kind="mp4";url=file;bytes=data
        }
        else if let value=board.string(forType:.string) { kind="text";bytes=Data(value.utf8) }
        else {status.stringValue="收到事件，格式不匹配。";return}
        let hash=SHA256.hash(data:bytes).map {String(format:"%02x",$0)}.joined()
        guard hashes[kind]==hash,board.changeCount==version else {
            status.stringValue="收到事件，但内容与样本不同。";return
        }
        lastSample=version
        let proof="收到 ⌘V · \(bytes.count) 字节 · SHA-256 一致"
        if kind=="png" {
            guard let img=NSImage(data:bytes),img.isValid else {status.stringValue="图片解码失败";return}
            photo.image=img
            checks[kind]=proof+" · \(Int(img.size.width))×\(Int(img.size.height))"
        } else if let url {
            let av=AVPlayer(url:url)
            av.isMuted=true
            player.player=av
            av.play()
            DispatchQueue.main.asyncAfter(deadline:.now()+1.1) { [self] in
                av.pause()
                checks[kind]=proof+(av.currentTime().seconds>0 ? " · 已播放" : " · 播放未确认")
                draw()
            }
        } else {
            field.stringValue=String(decoding:bytes,as:UTF8.self)
            checks[kind]=proof
        }
        draw()
        status.stringValue="已在独立进程收到系统粘贴命令"
    }
    private func restore(){
        guard let snapshot else {return}
        defer { self.snapshot=nil;prepared=false }
        // 也允许从独立浏览器测试返回。仅当剪贴板仍为已登记的样本时才还原。
        let current=board.changeCount
        guard board.string(forType:tag)=="1",lastSample==current || isTestSample(),board.changeCount==current else {
            status.stringValue="剪贴板已变化，保留最新内容。";return
        }
        board.clearContents()
        status.stringValue = snapshot.isEmpty || board.writeObjects(snapshot) ? "已恢复测试前的剪贴板。" : "还原未完成"
    }
    private func isTestSample()->Bool {
        let data:Data
        if let png=board.data(forType:.png) {data=png}
        else if let value=board.string(forType:.fileURL),let file=URL(string:value),file.isFileURL,
                file.lastPathComponent=="随贴视频.mp4",let movie=try? Data(contentsOf:file){data=movie}
        else if let value=board.string(forType:.string){data=Data(value.utf8)}
        else {return false}
        return hashes.values.contains(SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined())
    }
    @objc private func finish(){restore()}
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {true}
    func applicationWillTerminate(_ notification:Notification){restore()}
}

@main
struct Receiver {
    static func main(){
        let app=NSApplication.shared
        let delegate=PasteReceiver()
        app.delegate=delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) {app.run()}
    }
}
