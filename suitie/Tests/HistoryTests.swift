import AppKit
import AVFoundation

@main
struct HistoryTests {
    static func main() async throws {
        let args = CommandLine.arguments
        if args.count == 5 && args[1] == "--receive" {
            let board = NSPasteboard(name:.init(args[2]))
            let data = try Data(contentsOf:URL(fileURLWithPath:args[4]))
            if args[3] == "files" {
                let urls = board.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as! [URL]
                let copied = try Data(contentsOf:urls[0])
                precondition(urls.count == 2 && copied == data)
            } else { precondition(board.data(forType:.init(args[3])) == data) }
            print("独立接收进程校验通过 \(args[3])")
            return
        }
        func verify(_ board:NSPasteboard,_ type:String,_ url:URL) throws {
            let task = Process()
            task.executableURL = URL(fileURLWithPath:args[0])
            task.arguments = ["--receive",board.name.rawValue,type,url.path]
            try task.run()
            task.waitUntilExit()
            precondition(task.terminationStatus == 0)
        }
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let cache = root.appendingPathComponent("History")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let input = NSPasteboard.withUniqueName()
        let output = NSPasteboard.withUniqueName()
        defer { input.releaseGlobally(); output.releaseGlobally() }
        let start = Date(timeIntervalSince1970: 1800000000)
        let store = try History(root: cache)
        // 旧版设置没有菜单栏开关，升级时保留原入口。
        let legacy = #"{"introduced":true,"recording":false,"minutes":30,"capacityMB":500,"excluded":"","direct":false,"shortcut":1,"traditional":false}"#
        var upgraded = try JSONDecoder().decode(Settings.self,from:Data(legacy.utf8))
        precondition(upgraded.showsMenuBarIcon && !upgraded.direct)
        upgraded.showsMenuBarIcon = false
        try store.configure(upgraded,now:start)
        let savedMenu = try History(root:cache).state.settings
        precondition(!savedMenu.showsMenuBarIcon && savedMenu.shortcut == 1)
        var config = Settings()
        config.minutes = 5
        try store.configure(config, now: start)
        func send(_ items: [NSPasteboardItem]) {
            input.clearContents()
            precondition(input.writeObjects(items))
        }
        func collect(_ seconds: Double = 0) throws -> Clip {
            let sample = try Reader.snapshot(input, source: "测试", bundle: "test.sample", settings: config)
            return try store.insert(sample!, now: start.addingTimeInterval(seconds))
        }
        let rich = NSPasteboardItem()
        rich.setString("测试文字", forType: .string)
        rich.setData(Data("{\\rtf1 Hi}".utf8), forType: .rtf)
        send([rich])
        let text = try collect()
        try Writer.copy([text], root: cache, to: output)
        precondition(output.string(forType: .string) == "测试文字")
        precondition(output.data(forType: .rtf) == Data("{\\rtf1 Hi}".utf8))
        let loop = try Reader.snapshot(output, source: "", bundle: "", settings: config)
        precondition(loop == nil)
        let textAgain = try collect(1)
        precondition(textAgain.id == text.id && store.state.clips.count == 1)
        try store.pin([text.id], value: true, now: start.addingTimeInterval(1))
        let secret = NSPasteboardItem()
        secret.setString("不采集", forType: .string)
        secret.setString("true", forType: .init("org.nspasteboard.ConcealedType"))
        send([secret])
        let ignored = try Reader.snapshot(input, source: "系统", bundle: "", settings: config)
        precondition(ignored == nil)
        config.excluded = "工作钱包,保密应用"
        let plain = NSPasteboardItem()
        plain.setString("保密", forType: .string)
        send([plain])
        let blocked = try Reader.snapshot(input, source: "工作钱包", bundle: "other", settings: config)
        precondition(blocked == nil)
        // 列表规则存精确标识；升级旧数据后保留模糊输入和内置过滤。
        var pickerConfig = try JSONDecoder().decode(Settings.self,from:JSONEncoder().encode(config))
        precondition(pickerConfig.selectedExcludedApps.isEmpty && pickerConfig.blocks("工作钱包","other"))
        pickerConfig.setSelectedExcludedApps(["com.google.Chrome","COM.GOOGLE.CHROME","", " com.example.Other "])
        precondition(pickerConfig.selectedExcludedApps == ["com.google.chrome","com.example.other"])
        precondition(pickerConfig.blocks("Google Chrome","COM.GOOGLE.CHROME"))
        precondition(!pickerConfig.blocks("Google Chrome Beta","com.google.Chrome.beta"))
        precondition(!pickerConfig.blocks("Google Chrome Canary","com.google.Chrome.canary"))
        precondition(!pickerConfig.blocks("Google Chrome",""))
        precondition(pickerConfig.blocks("","com.apple.Passwords") && pickerConfig.blocks("","com.apple.keychainaccess"))
        let pickerBlocked = try Reader.snapshot(input,source:"Chrome",bundle:"com.google.Chrome",settings:pickerConfig)
        precondition(pickerBlocked == nil)
        let pickerAllowed = try Reader.snapshot(input,source:"Chrome Beta",bundle:"com.google.Chrome.beta",settings:pickerConfig)
        precondition(pickerAllowed != nil)
        let chromeOrigin = NSPasteboardItem()
        chromeOrigin.setString("com.google.Chrome",forType:.init("org.nspasteboard.source"))
        chromeOrigin.setString("按应用过滤",forType:.string)
        send([chromeOrigin])
        let markerBlocked = try Reader.snapshot(input,source:"另一个应用",bundle:"com.test",settings:pickerConfig)
        precondition(markerBlocked == nil)
        let pickerRoot = root.appendingPathComponent("PickerHistory")
        try History(root:pickerRoot).configure(pickerConfig,now:start)
        var reloadedPicker = try History(root:pickerRoot).state.settings
        precondition(reloadedPicker == pickerConfig && reloadedPicker.excluded == config.excluded)
        reloadedPicker.setSelectedExcludedApps([])
        precondition(!reloadedPicker.blocks("Chrome","com.google.Chrome"))
        precondition(reloadedPicker.blocks("工作钱包","other") && reloadedPicker.blocks("","com.apple.Passwords"))
        let image = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
        let pic = NSPasteboardItem()
        pic.setData(image, forType: .png)
        pic.setString("附带文字", forType: .string)
        send([pic])
        let photo = try collect(3)
        precondition(photo.kind == .image)
        try Writer.copy([photo], root: cache, to: output)
        precondition(output.data(forType: .png) == image)
        let png = root.appendingPathComponent("测试.png")
        try image.write(to:png)
        try verify(output,NSPasteboard.PasteboardType.png.rawValue,png)
        let fixture = URL(fileURLWithPath:args[1])
        let bytes = try Data(contentsOf:fixture)
        let video = root.appendingPathComponent("片段.mp4")
        let doc = root.appendingPathComponent("随附 文档.txt")
        try bytes.write(to: video)
        try Data("文件内容".utf8).write(to: doc)
        let movie = NSPasteboardItem()
        movie.setData(bytes, forType: .init("public.mpeg-4"))
        send([movie])
        let raw = try collect(4)
        precondition(raw.kind == .video)
        try Writer.copy([raw], root: cache, to: output)
        precondition(output.data(forType: .init("public.mpeg-4")) == bytes)
        precondition(output.string(forType: .fileURL) != nil)
        try verify(output,"public.mpeg-4",fixture)
        let urls = [video,doc].map { url -> NSPasteboardItem in
            let part = NSPasteboardItem()
            part.setString(url.absoluteString, forType: .fileURL)
            return part
        }
        send(urls)
        let group = try collect(5)
        try fm.removeItem(at: video)
        let restored = try History(root: cache)
        let saved = restored.state.clips.first!
        precondition(saved.id == group.id && saved.parts.count == 2 && restored.state.settings.minutes == 5)
        try Writer.copy([saved], root: cache, to: output)
        let copies = output.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly:true]) as! [URL]
        precondition(copies.count == 2 && copies[0].lastPathComponent == "片段.mp4" && copies[1].lastPathComponent == doc.lastPathComponent)
        try verify(output,"files",fixture)
        let returned = try Data(contentsOf: copies[0])
        precondition(returned == bytes && copies[0] != video && copies[1] != doc)
        let playable = try await AVURLAsset(url: copies[0]).load(.isPlayable)
        precondition(playable)
        try restored.expire(now: start.addingTimeInterval(304))
        precondition(restored.state.clips.map(\.id) == [saved.id,text.id])
        try restored.expire(now: start.addingTimeInterval(306))
        precondition(restored.state.clips.map(\.id) == [text.id])
        precondition(!fm.fileExists(atPath: copies[0].path) && fm.fileExists(atPath: doc.path))
        output.clearContents()
        output.setString("原内容", forType: .string)
        do {
            try Writer.copy([saved], root: cache, to: output)
            fatalError("已清理内容被错误回贴")
        } catch { precondition(output.string(forType: .string) == "原内容") }
        try restored.pin([text.id], value: false, now: start.addingTimeInterval(307))
        precondition(restored.state.clips.isEmpty)
        let longText = String(repeating:"一段文字",count:18000)
        let long = NSPasteboardItem()
        long.setString(longText, forType:.string)
        send([long])
        let sample = try Reader.snapshot(input,source:"",bundle:"",settings:config)!
        let some = try restored.insert(sample)
        try Writer.copy([some],root:cache,to:output,plain:true)
        guard output.string(forType:.string) == longText else { throw ClipError.restore }
        let originalCount = restored.state.clips.count
        var small = config
        small.capacityMB = 1
        try restored.configure(small)
        try restored.pin([some.id],value:true)
        let big = root.appendingPathComponent("较大的文件.mov")
        try Data(repeating:1,count:900000).write(to:big)
        do {
            try restored.insert(Sample(entries:[.file(big)],source:"",bundle:""))
            fatalError("不应驱逐置顶项目")
        } catch ClipError.full {}
        precondition(restored.state.clips.count == originalCount)
        try restored.setDeadline([some.id],minutes:1,now:start)
        try restored.expire(now:start.addingTimeInterval(61))
        precondition(restored.state.clips.first?.pinned == true && restored.state.clips.first?.inHistory == false)
        try restored.remove([some.id],from:.pinned,now:start.addingTimeInterval(62))
        precondition(restored.state.clips.isEmpty)
        let watcher = Monitor(board:input)
        precondition(!watcher.changed(settings:config))
        config.recording = true
        precondition(!watcher.changed(settings:config))
        input.clearContents()
        input.setString("第一次",forType:.string)
        precondition(watcher.changed(settings:config) && !watcher.changed(settings:config))
        config.pauseUntil = Date().addingTimeInterval(60)
        input.clearContents()
        input.setString("暂停期间",forType:.string)
        precondition(!watcher.changed(settings:config))
        config.pauseUntil = nil
        precondition(!watcher.changed(settings:config))
        input.clearContents()
        input.setString("恢复后",forType:.string)
        precondition(watcher.changed(settings:config))
        var invalid = config
        invalid.shortcut = 100
        do {
            try restored.configure(invalid)
            throw ClipError.unsupported
        } catch ClipError.storage {}
        let origin = NSPasteboardItem()
        origin.setString("com.agilebits.onepassword",forType:.init("org.nspasteboard.source"))
        origin.setString("来源已被忽略",forType:.string)
        send([origin])
        let skipped = try Reader.snapshot(input, source:"其他前台应用",bundle:"com.test",settings:config)
        guard skipped == nil else { throw ClipError.privateItem }
        let originalPNG = NSPasteboardItem()
        originalPNG.setString(png.absoluteString,forType:.fileURL)
        send([originalPNG])
        let filePNG = try restored.insert(Reader.snapshot(input,source:"",bundle:"",settings:config)!)
        try Writer.copy([filePNG],root:cache,to:output)
        try verify(output,NSPasteboard.PasteboardType.png.rawValue,png)
        precondition(output.string(forType:.fileURL) != nil)
        var never = config
        never.minutes = 0
        try restored.configure(never)
        try restored.expire(now:Date().addingTimeInterval(60*60*24*365))
        precondition(restored.state.clips.first?.id == filePNG.id)
        // 旧索引没有分组和别名。命名不改文件路径或系统剪贴内容。
        let oldIndex = try History(root:cache)
        try oldIndex.organize([filePNG.id],alias:"  海报  ",group:"  宣传   ")
        let revived = try History(root:cache)
        let labeled = revived.state.clips.first!
        precondition(labeled.group == "宣传" && labeled.alias == "海报" && labeled.pinned)
        precondition(labeled.title == png.lastPathComponent)
        try Writer.copy([labeled],root:cache,to:output)
        precondition(output.data(forType:.png) == image)
        let sourceText = try revived.insert(sample)
        let entire = try Writer.text([sourceText],root:cache)
        precondition(entire == longText)
        try Writer.writeText("编辑后的新文字",to:output)
        precondition(output.string(forType:.string) == "编辑后的新文字")
        let preserved = try Writer.text([sourceText],root:cache)
        precondition(preserved == longText)
        try revived.organize([filePNG.id,sourceText.id],alias:nil,group:"草稿")
        precondition(revived.state.clips.allSatisfy { $0.group == "草稿" && $0.pinned })
        precondition(revived.state.clips.last?.alias == "海报")
        try revived.pin([filePNG.id],value:false)
        precondition(revived.state.clips.last?.group == nil)
        try revived.organize([sourceText.id],alias:"",group:"")
        precondition(revived.state.clips.first?.group == nil && revived.state.clips.first?.alias == nil)
        do {
            try revived.organize([filePNG.id,UUID()],alias:nil,group:"不能部分修改")
            fatalError("已过期的选择不能覆盖分组")
        } catch ClipError.missing {}
        precondition(revived.state.clips.last?.group == nil)
        // 新建空标签、重复收藏、历史过期和按标签删除必须互相独立。
        let location = root.appendingPathComponent("board-test")
        let boards = try History(root:location)
        var limits = Settings()
        limits.minutes = 1
        limits.capacityMB = 1
        try boards.configure(limits,now:start)
        let a = Board(name:"方案",color:0), b = Board(name:"常用",color:2)
        try boards.saveBoard(a,now:start)
        try boards.saveBoard(b,now:start)
        let empty = try History(root:location)
        precondition(empty.state.version == 2 && empty.state.boards == [a,b])
        let item = Sample(entries:[.values([("public.png",image)],"")],source:"测试",bundle:"")
        let savedImage = try boards.insert(item,now:start)
        let keys:Set<UUID> = [savedImage.id]
        try boards.add(keys,to:a.id,now:start)
        try boards.add(keys,to:b.id,now:start)
        try boards.add(keys,to:b.id,now:start)
        try boards.setDeadline(keys,minutes:1,now:start)
        let later = start.addingTimeInterval(90)
        try boards.expire(now:later)
        let reopened = try History(root:location)
        let keep = reopened.state.clips[0]
        precondition(!keep.inHistory && keep.boardIDs == [a.id,b.id] && keep.expiration(limits) == nil)
        try Writer.copy([keep],root:location,to:output)
        precondition(output.data(forType:.png) == image)
        try reopened.remove(keys,from:.board(a.id),now:later)
        precondition(reopened.state.clips.first?.boardIDs == [b.id])
        let again = try reopened.insert(item,now:later)
        precondition(again.id == savedImage.id && again.inHistory && again.boardIDs == [b.id])
        try reopened.remove(keys,from:.history,now:later)
        precondition(!reopened.state.clips[0].inHistory)
        var renamed = b
        renamed.name = "常驻"
        renamed.color = 4
        try reopened.saveBoard(renamed,now:later)
        precondition(reopened.state.boards.last == renamed)
        let oversized = Sample(entries:[.values([("public.data",Data(count:1024*1024))],"")],source:"",bundle:"")
        do { try reopened.insert(oversized,now:later); fatalError("不能挤掉标签内的内容") }
        catch ClipError.full {}
        precondition(fm.fileExists(atPath:keep.folder(location).path))
        try reopened.deleteBoard(b.id,now:later)
        precondition(reopened.state.clips.isEmpty && !fm.fileExists(atPath:keep.folder(location).path))
        precondition(reopened.state.boards == [a])
        var fresh = Settings()
        precondition(!fresh.introduced && !fresh.listening)
        fresh.completeIntroduction(record:false,direct:true)
        precondition(fresh.introduced && !fresh.recording && fresh.direct)
        fresh.completeIntroduction(record:true,direct:false)
        precondition(fresh.listening && !fresh.direct)
        try revived.configure(fresh)
        let reloaded = try History(root:cache)
        precondition(reloaded.state.settings.introduced && !reloaded.state.settings.direct)
        print("隔离剪贴板测试通过。富文本、图片、原始视频、文件组、副本回贴、重启、隐私、过期清理和置顶行为均符合预期。")
    }
}
