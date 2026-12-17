import AppKit
import CoreText

@main
struct OCRTests {
    @MainActor static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let board = NSPasteboard.withUniqueName()
        defer { try? FileManager.default.removeItem(at:root); board.releaseGlobally() }
        let model = try Model(root:root,board:board)
        var settings = model.settings
        precondition(!settings.indexesImageText)

        func wait(_ check: () -> Bool) async throws {
            for _ in 0..<160 {
                if check() { return }
                try await Task.sleep(nanoseconds:50_000_000)
            }
            throw ClipError.unavailable
        }

        func fixture(_ english:String) -> Data {
            let context = CGContext(data:nil,width:1000,height:240,bitsPerComponent:8,bytesPerRow:0,
                                    space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.setFillColor(CGColor(gray:1,alpha:1))
            context.fill(CGRect(x:0,y:0,width:1000,height:240))
            let lines = [english,"随贴测试"]
            for (i,string) in lines.enumerated() {
                let caption = NSAttributedString(string:string,attributes:[
                    .font:NSFont.systemFont(ofSize:65,weight:.semibold),
                    .foregroundColor:NSColor.black
                ])
                context.textPosition = CGPoint(x:45,y:CGFloat(155-i*95))
                CTLineDraw(CTLineCreateWithAttributedString(caption),context)
            }
            return NSBitmapImageRep(cgImage:context.makeImage()!).representation(using:.png,properties:[:])!
        }
        func collect(_ data:Data,_ source:String,_ bundle:String) {
            let item = NSPasteboardItem()
            item.setData(data,forType:.png)
            board.clearContents()
            precondition(board.writeObjects([item]))
            model.collect(source:source,bundle:bundle)
        }
        let png = fixture("MEETING NOTES")
        collect(png,"测试来源","test.ocr.example")
        try await wait { model.state.clips.count == 1 && model.pending == 0 }
        let first = model.state.clips[0]
        precondition(first.ocrText == nil && first.text.isEmpty)
        precondition(tryExtract(first,root:root).contains("MEETING NOTES"))
        let legacySettings = try JSONEncoder().encode(settings)
        let legacy = try JSONDecoder().decode(Settings.self,from:legacySettings)
        precondition(!legacy.indexesImageText)
        model.query = "meeting notes"
        precondition(model.visible.isEmpty)
        settings.indexesImageText = true
        model.configure(settings)
        try await wait { model.visible.first?.id == first.id }
        precondition(model.state.clips[0].ocrText?.contains("随贴测试") == true)
        model.query = "贴测"
        precondition(model.visible.map(\.id) == [first.id])
        let persisted = try History(root:root).state
        precondition(persisted.settings.indexesImageText && persisted.clips[0].ocrText?.contains("MEETING NOTES") == true)
        precondition(model.state.clips[0].text.isEmpty)
        model.use(model.visible,direct:false)
        precondition(board.data(forType:.png) == png)
        let manualText = model.state.clips[0].ocrText!
        model.startAction(.compose,model.visible)
        model.sendEdited(manualText,direct:false)
        precondition(board.string(forType:.string) == manualText)
        collect(fixture("NEXT PROJECT"),"另一个应用","test.ocr.later")
        model.query = "next project"
        try await wait { model.visible.first?.bundle == "test.ocr.later" }
        let second = model.visible[0]
        // 新的忽略规则会清除该来源的已有索引，新图片也不会入库。
        settings.setSelectedExcludedApps(["test.ocr.later"])
        model.configure(settings)
        try await wait { model.settings.selectedExcludedApps.contains("test.ocr.later") && model.pending == 0 }
        precondition(model.visible.isEmpty && model.state.clips.first(where:{ $0.id == second.id })?.ocrText == nil)
        collect(fixture("IGNORE ME"),"另一个应用","test.ocr.later")
        precondition(model.state.clips.count == 2 && model.pending == 0)
        settings.indexesImageText = false
        model.configure(settings)
        try await wait { !model.settings.indexesImageText && model.pending == 0 }
        model.query = "meeting"
        precondition(model.visible.isEmpty && model.state.clips.allSatisfy { $0.ocrText == nil })
        let cleared = try History(root:root).state
        precondition(cleared.clips.allSatisfy { $0.ocrText == nil })
        settings.indexesImageText = true
        model.configure(settings)
        try await wait { model.visible.first?.id == first.id }
        model.remove([first.id])
        try await wait { model.state.clips.count == 1 && model.pending == 0 }
        let deleted = try History(root:root).state
        precondition(model.visible.isEmpty && deleted.clips.allSatisfy { $0.ocrText == nil })
        print("OCR 验证通过：中英文、旧图补识别、新图检索、复制、排除、关闭及删除。")
    }
    private static func tryExtract(_ clip:Clip,root:URL) -> String {
        (try? Extract.recognize(clip.previewURL(root)!)) ?? ""
    }
}
