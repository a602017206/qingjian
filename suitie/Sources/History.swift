import AppKit
import UniformTypeIdentifiers
import CryptoKit

enum Kind: String, Codable, CaseIterable {
    case text, link, image, video, audio, pdf, file, other
    static func from(_ type: UTType?) -> Kind {
        guard let type else { return .other }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
        if type.conforms(to: .audio) { return .audio }
        if type.conforms(to: .image) { return .image }
        if type.conforms(to: .pdf) { return .pdf }
        if type.conforms(to: .url) { return .link }
        if type.conforms(to: .text) { return .text }
        return .other
    }
}
struct Settings: Codable, Equatable {
    var introduced = false
    var recording = false
    var pauseUntil: Date?
    var minutes = 7 * 1440
    var capacityMB = 4096
    var excluded = ""
    // 独立于手输规则。旧版数据没有此键，解码时保持兼容。
    private var excludedBundleIDs: [String]?
    var selectedExcludedApps: Set<String> {
        Set((excludedBundleIDs ?? []).map { $0.lowercased() })
    }
    mutating func setSelectedExcludedApps(_ bundleIDs: [String]) {
        let normalized = Set(bundleIDs.map { $0.trimmingCharacters(in:.whitespacesAndNewlines).lowercased() }).filter { !$0.isEmpty }
        excludedBundleIDs = normalized.isEmpty ? nil : normalized.sorted()
    }
    // 未明确选择时不自动提取图片上的文字。没有该键的旧索引仍可读取。
    private var imageTextIndexing: Bool?
    var indexesImageText: Bool {
        get { imageTextIndexing == true }
        set { imageTextIndexing = newValue ? true : nil }
    }
    var direct = true
    // 旧版没有此字段，继续显示原来的菜单栏入口。
    private var menuBarIcon: Bool?
    var showsMenuBarIcon: Bool {
        get { menuBarIcon ?? true }
        set { menuBarIcon = newValue }
    }
    static let shortcuts = ["⇧⌘V","⌥⌘V","⌃⌥V","⇧⌥⌘V"]
    var shortcut = 0
    var traditional = false
    var listening: Bool { recording && (pauseUntil ?? .distantPast) <= Date() }
    mutating func completeIntroduction(record:Bool,direct:Bool) {
        introduced = true
        recording = record
        pauseUntil = nil
        self.direct = direct
    }
    func blocks(_ name: String, _ bundle: String) -> Bool {
        if !bundle.isEmpty, excludedBundleIDs?.contains(where:{ $0.caseInsensitiveCompare(bundle) == .orderedSame }) == true {
            return true
        }
        let denied = ["1password","onepassword","bitwarden","keepass","dashlane","lastpass","com.apple.passwords","com.apple.keychainaccess"] +
            excluded.components(separatedBy: CharacterSet(charactersIn: ",，\n")).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let source = name + " " + bundle
        return denied.contains { !$0.isEmpty && source.localizedCaseInsensitiveContains($0) }
    }
}
enum ClipError: String, Error {
    case unavailable, changed, missing, tooLarge, full, storage, restore, privateItem, duplicate, unsupported
}
struct Representation: Codable {
    let type: String
    let file: String
}
struct Part: Codable {
    var file: String?
    var reference: String?
    var representations: [Representation] = []
    var preview: String?
    var kind: Kind = .other
}
struct Board: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var color: Int
    var valid: Bool { !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && name.count <= 40 && (0..<8).contains(color) }
}
enum ShelfTab: Hashable {
    case history, pinned, board(UUID)
    func contains(_ clip:Clip) -> Bool {
        switch self {
        case .history: return clip.inHistory
        case .pinned: return clip.pinned
        case .board(let id): return clip.boardIDs.contains(id)
        }
    }
}
struct Clip: Identifiable, Codable {
    private(set) var memberships: [UUID]?
    var boardIDs: [UUID] {
        get { memberships ?? [] }
        set { memberships = newValue.isEmpty ? nil : newValue }
    }
    var historyHidden: Bool?
    var inHistory: Bool { historyHidden != true }
    var protected: Bool { pinned || !boardIDs.isEmpty }

    let id: UUID
    var date: Date
    var pinned = false
    var alias: String?
    var group: String?
    var expires: Date?
    var source: String
    var bundle: String
    var title: String
    var text: String
    var parts: [Part]
    var bytes: Int64
    var digest: String?
    // nil 表示未处理；空串表示已处理但无文字。与原文和粘贴格式分开。
    var ocrText: String?
    static let ocrIndexLimit = 16384
    func canIndexImageText(_ settings:Settings,now:Date = Date()) -> Bool {
        settings.indexesImageText && kind == .image && !settings.blocks(source,bundle) &&
            (expiration(settings) ?? .distantFuture) > now
    }
    var kind: Kind { parts.count == 1 ? parts[0].kind : .file }
    var directoryOnly: Bool { parts.contains { $0.reference != nil } }
    func expiration(_ settings: Settings) -> Date? {
        protected ? nil : historyExpiration(settings)
    }
    func historyExpiration(_ settings:Settings) -> Date? {
        guard inHistory else { return nil }
        if let expires { return expires }
        return settings.minutes > 0 ? date.addingTimeInterval(Double(settings.minutes) * 60) : nil
    }
    func folder(_ root: URL) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }
    func previewURL(_ root: URL) -> URL? {
        guard let first = parts.first, let relative = first.preview ?? first.file else { return nil }
        return folder(root).appendingPathComponent(relative)
    }
}
struct State: Codable {
    var version = 1
    fileprivate var savedBoards: [Board]?
    var boards: [Board] {
        get { savedBoards ?? [] }
        set { savedBoards = newValue; version = 2 }
    }
    var settings = Settings()
    var clips: [Clip] = []
    var total: Int64 { clips.reduce(0) { $0 + $1.bytes } }
}
struct Sample {
    enum Entry {
        case file(URL)
        case values([(String,Data)],String)
    }
    let entries: [Entry]
    let source: String
    let bundle: String
}

enum Reader {
    static let output = NSPasteboard.PasteboardType("app.suitie.history-output")
    static let blocked: Set<String> = [
        output.rawValue,"org.nspasteboard.ConcealedType","org.nspasteboard.TransientType",
        "org.nspasteboard.AutoGeneratedType","com.agilebits.onepassword","com.qingjian.clipboard.output"
    ]
    static let rawLimit = 256 * 1024 * 1024
    static func snapshot(_ board: NSPasteboard, source: String, bundle: String, settings: Settings) throws -> Sample? {
        guard !settings.blocks(source,bundle) else { return nil }
        let change = board.changeCount
        guard let items = board.pasteboardItems, !items.isEmpty else { throw ClipError.unavailable }
        guard items.count <= 200 else { throw ClipError.tooLarge }
        if items.contains(where: { item in item.types.contains { blocked.contains($0.rawValue) } }) { return nil }
        // 快速切换应用时，前台进程可能已变化。也检查来源提供的程序标识。
        for item in items {
            if let origin = item.string(forType:.init("org.nspasteboard.source")), settings.blocks("",origin) { return nil }
        }
        var entries = [Sample.Entry]()
        var bytes = 0
        for item in items {
            if let path = item.string(forType: .fileURL) {
                guard let url = URL(string:path), url.isFileURL, url.host == nil || url.host == "" || url.host == "localhost" else { throw ClipError.unsupported }
                entries.append(.file(url))
                continue
            }
            let text = item.string(forType:.string) ?? item.string(forType:.URL) ?? ""
            if text.range(of: #"-----BEGIN [\w ]*PRIVATE KEY-----|(?:gh[pousr]_|github_pat_|sk-)[\w-]{20,}|(?:password|token|密码|密碼)\s*[:=]\s*\S+"#,options:[.regularExpression,.caseInsensitive]) != nil { return nil }
            var values = [(String,Data)]()
            for type in item.types {
                let identifier = type.rawValue
                if identifier.localizedCaseInsensitiveContains("filepromise") ||
                    identifier.localizedCaseInsensitiveContains("promised-file") ||
                    ["NSFilenamesPboardType","com.apple.pasteboard.promised-file-url","com.apple.finder.node"].contains(identifier) { continue }
                guard let data = item.data(forType:type), !data.isEmpty else { continue }
                bytes += data.count
                guard bytes <= rawLimit else { throw ClipError.tooLarge }
                values.append((identifier,data))
            }
            guard !values.isEmpty else { throw ClipError.unsupported }
            entries.append(.values(values,text))
        }
        guard board.changeCount == change else { throw ClipError.changed }
        return Sample(entries:entries, source:source, bundle:bundle)
    }
}

enum Writer {
    static func text(_ clips:[Clip],root:URL) throws -> String {
        guard clips.allSatisfy({ !$0.text.isEmpty }) else { throw ClipError.unsupported }
        // 索引只含预览。纯文本与多选拼接都从完整的原始表示中读取。
        let strings = try clips.flatMap { clip in
            try clip.parts.map { part -> String in
                guard let value = part.representations.first(where:{ $0.type == NSPasteboard.PasteboardType.string.rawValue }) ??
                        part.representations.first(where:{ $0.type == NSPasteboard.PasteboardType.URL.rawValue }) else { throw ClipError.unsupported }
                let original = NSPasteboardItem()
                let type = NSPasteboard.PasteboardType(value.type)
                guard let data = try? Data(contentsOf:clip.folder(root).appendingPathComponent(value.file)),
                      original.setData(data,forType:type), let text = original.string(forType:type) else { throw ClipError.missing }
                return text
            }
        }
        return strings.joined(separator:"\n")
    }

    static func writeText(_ text:String,to board:NSPasteboard) throws {
        let item = NSPasteboardItem()
        guard !text.isEmpty, item.setString(text,forType:.string),
              item.setString("1",forType:Reader.output) else { throw ClipError.restore }
        board.clearContents()
        guard board.writeObjects([item]) else { throw ClipError.restore }
    }

    static func copy(_ clips: [Clip], root: URL, to board: NSPasteboard, plain: Bool = false) throws {
        guard !clips.isEmpty else { throw ClipError.missing }
        var items = [NSPasteboardItem]()
        let joined = clips.count > 1 && clips.allSatisfy { [.text,.link].contains($0.kind) && !$0.text.isEmpty }
        if plain || joined {
            return try writeText(text(clips,root:root),to:board)
        } else {
            for clip in clips {
                let base = clip.folder(root)
                for part in clip.parts {
                    let item = NSPasteboardItem()
                    for value in part.representations {
                        let url = base.appendingPathComponent(value.file)
                        guard let data = try? Data(contentsOf:url,options:.mappedIfSafe),
                              item.setData(data, forType:.init(value.type)) else { throw ClipError.missing }
                    }
                    var shared = part.file.map { base.appendingPathComponent($0) } ?? part.reference.map { URL(fileURLWithPath:$0) }
                    if shared == nil && [.video,.audio,.pdf,.image].contains(part.kind), let preview = part.preview {
                        shared = base.appendingPathComponent(preview)
                    }
                    if let url = shared {
                        guard FileManager.default.fileExists(atPath:url.path),
                              item.setString(url.absoluteString, forType:.fileURL) else { throw ClipError.missing }
                        // 文件形式与实际媒体类型共存，兼容文件管理器和只接收图片的编辑器。
                        if part.file != nil, let type = UTType(filenameExtension:url.pathExtension),
                           [.image,.pdf].contains(part.kind),
                           let bytes = try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize, bytes <= 48*1024*1024,
                           let data = try? Data(contentsOf:url,options:.mappedIfSafe) {
                            item.setData(data, forType:.init(type.identifier))
                        }
                    }
                    guard !item.types.isEmpty else { throw ClipError.unsupported }
                    items.append(item)
                }
            }
        }
        for item in items { item.setString("1", forType:Reader.output) }
        // 所有输入验证完成后再替换剪贴板，失效文件不能清空用户当前内容。
        board.clearContents()
        guard board.writeObjects(items) else { throw ClipError.restore }
    }
}

// 仅由单个串行队列调用。媒体与索引分离，先原子更新索引，再回收失去引用的副本。
final class History {
    let root: URL
    private let fm = FileManager.default
    private var index: URL { root.appendingPathComponent("history.json") }
    private(set) var state = State()
    init(root: URL) throws {
        self.root = root
        try fm.createDirectory(at:root, withIntermediateDirectories:true, attributes:[.posixPermissions:0o700])
        if fm.fileExists(atPath:index.path) {
            let data = try Data(contentsOf:index)
            state = try JSONDecoder().decode(State.self, from:data)
            let boardIDs = Set(state.boards.map(\.id))
            guard (state.version == 1 || state.version == 2 && state.savedBoards != nil),
                  boardIDs.count == state.boards.count, state.boards.allSatisfy(\.valid), Settings.shortcuts.indices.contains(state.settings.shortcut), state.settings.minutes >= 0, state.settings.minutes <= 5256000,
                  (1...102400).contains(state.settings.capacityMB),
                  Set(state.clips.map(\.id)).count == state.clips.count else { throw ClipError.storage }
            for clip in state.clips {
                guard Set(clip.boardIDs).isSubset(of:boardIDs), !clip.parts.isEmpty, clip.bytes >= 0, clip.bytes <= 102400*1024*1024 else { throw ClipError.storage }
                for p in clip.parts {
                    for relative in [p.file,p.preview].compactMap({$0}) + p.representations.map(\.file) {
                        guard !relative.isEmpty, !relative.hasPrefix("/"), !relative.split(separator:"/").contains("..") else { throw ClipError.storage }
                    }
                }
            }
        }
        try purgeUnused()
    }
    private func purgeUnused() throws {
        let live = Set(state.clips.map { $0.id.uuidString })
        for url in try fm.contentsOfDirectory(at:root, includingPropertiesForKeys:nil) {
            let name = url.lastPathComponent
            if UUID(uuidString:name) != nil && !live.contains(name) { try fm.removeItem(at:url) }
        }
    }
    private func commit(_ proposed: State, now: Date, keeping: UUID? = nil) throws {
        var next = proposed
        for i in next.clips.indices {
            if let end = next.clips[i].historyExpiration(next.settings), end <= now {
                next.clips[i].historyHidden = true
            }
        }
        // 只有最后一个入口也被移除时，才释放附件。
        next.clips.removeAll { !$0.inHistory && !$0.protected }
        if next.version == 1 && next.clips.contains(where:{ !$0.inHistory }) { next.boards = [] }
        let cap = Int64(next.settings.capacityMB)*1024*1024
        var bytes = next.total
        while bytes > cap || next.clips.count > 2000 {
            guard let index = next.clips.lastIndex(where: {!$0.protected && $0.id != keeping}) else { throw ClipError.full }
            bytes -= next.clips.remove(at:index).bytes
        }
        let data = try JSONEncoder().encode(next)
        try data.write(to:index,options:.atomic)
        let outdated = Set(state.clips.map(\.id)).subtracting(next.clips.map(\.id))
        state = next
        for id in outdated {
            let url = root.appendingPathComponent(id.uuidString)
            if fm.fileExists(atPath:url.path) { try fm.removeItem(at:url) }
        }
    }
    func configure(_ settings: Settings, now: Date = Date()) throws {
        guard Settings.shortcuts.indices.contains(settings.shortcut), (0...5256000).contains(settings.minutes), (1...102400).contains(settings.capacityMB) else { throw ClipError.storage }
        var next = state
        next.settings = settings
        for i in next.clips.indices where next.clips[i].ocrText != nil &&
            !next.clips[i].canIndexImageText(settings,now:now) {
            next.clips[i].ocrText = nil
        }
        try commit(next,now:now)
    }
    func storeImageText(_ text:String,for id:UUID,now:Date = Date()) throws {
        // 识别时条目可能已被删除，或索引已被关闭。以写入时的设置为准。
        guard let i = state.clips.firstIndex(where:{ $0.id == id }),
              state.clips[i].ocrText == nil,
              state.clips[i].canIndexImageText(state.settings,now:now) else { return }
        var next = state
        next.clips[i].ocrText = String(text.prefix(Clip.ocrIndexLimit))
        try commit(next,now:now)
    }
    func expire(now: Date = Date()) throws {
        let settings = state.settings
        if state.clips.contains(where:{ ($0.historyExpiration(settings) ?? .distantFuture) <= now }) {
            try commit(state,now:now)
        }
    }
    // nil 保持原名，空字符串移除别名。分组仅作用于置顶项目。
    func organize(_ ids:Set<UUID>,alias:String?,group:String,now:Date = Date()) throws {
        var next = state
        let trimmed = group.trimmingCharacters(in:.whitespacesAndNewlines)
        let label = alias?.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !ids.isEmpty, ids.isSubset(of:Set(next.clips.map(\.id))) else { throw ClipError.missing }
        guard trimmed.count <= 40,(label?.count ?? 0) <= 80 else { throw ClipError.unsupported }
        for i in next.clips.indices where ids.contains(next.clips[i].id) {
            guard (next.clips[i].expiration(next.settings) ?? .distantFuture) > now else { throw ClipError.missing }
            next.clips[i].pinned = true
            next.clips[i].group = trimmed.isEmpty ? nil : trimmed
            if let label { next.clips[i].alias = label.isEmpty ? nil : label }
        }
        try commit(next,now:now)
    }
    func pin(_ ids: Set<UUID>, value: Bool, now: Date = Date()) throws {
        var next = state
        for i in next.clips.indices where ids.contains(next.clips[i].id) {
            next.clips[i].pinned = value
            if !value { next.clips[i].group = nil }
        }
        try commit(next,now:now)
    }
    func setDeadline(_ ids: Set<UUID>, minutes: Int, now: Date = Date()) throws {
        var next = state
        for i in next.clips.indices where ids.contains(next.clips[i].id) {
            next.clips[i].expires = minutes > 0 ? now.addingTimeInterval(Double(minutes)*60) : nil
        }
        try commit(next,now:now)
    }
    func saveBoard(_ board:Board, adding ids:Set<UUID> = [], now:Date = Date()) throws {
        guard board.valid else { throw ClipError.unsupported }
        var next = state
        if let index = next.boards.firstIndex(where:{$0.id == board.id}) {
            next.boards[index] = board
        } else { next.boards.append(board) }
        try attach(ids,to:board.id,in:&next,now:now)
        try commit(next,now:now)
    }
    private func attach(_ ids:Set<UUID>,to board:UUID,in next:inout State,now:Date) throws {
        guard next.boards.contains(where:{$0.id == board}),
              ids.isSubset(of:Set(next.clips.map(\.id))) else { throw ClipError.missing }
        for i in next.clips.indices where ids.contains(next.clips[i].id) {
            guard (next.clips[i].expiration(next.settings) ?? .distantFuture) > now else { throw ClipError.missing }
            if !next.clips[i].boardIDs.contains(board) { next.clips[i].boardIDs.append(board) }
        }
    }
    func add(_ ids:Set<UUID>,to board:UUID,now:Date = Date()) throws {
        var next = state
        try attach(ids,to:board,in:&next,now:now)
        try commit(next,now:now)
    }
    func deleteBoard(_ id:UUID,now:Date = Date()) throws {
        var next = state
        next.boards.removeAll { $0.id == id }
        for i in next.clips.indices { next.clips[i].boardIDs.removeAll { $0 == id } }
        try commit(next,now:now)
    }
    func rename(_ id:UUID,to name:String,now:Date = Date()) throws {
        var next = state
        guard let i = next.clips.firstIndex(where:{$0.id == id}), name.count <= 80 else { throw ClipError.missing }
        next.clips[i].alias = name.isEmpty ? nil : name
        try commit(next,now:now)
    }
    func remove(_ ids: Set<UUID>, from tab:ShelfTab = .history, now: Date = Date()) throws {
        var next = state
        for i in next.clips.indices where ids.contains(next.clips[i].id) {
            switch tab {
            case .history: next.clips[i].historyHidden = true
            case .pinned: next.clips[i].pinned = false; next.clips[i].group = nil
            case .board(let id): next.clips[i].boardIDs.removeAll { $0 == id }
            }
        }
        try commit(next,now:now)
    }
    @discardableResult
    func insert(_ sample: Sample, now: Date = Date()) throws -> Clip {
        guard !sample.entries.isEmpty else { throw ClipError.unsupported }
        let id = UUID()
        let folder = root.appendingPathComponent(id.uuidString,isDirectory:true)
        let cap = Int64(state.settings.capacityMB)*1024*1024
        var parts = [Part](), labels = [String](), texts = [String]()
        var total: Int64 = 0
        var hash = SHA256()
        var allRaw = true
        var adopted = false
        try fm.createDirectory(at:folder,withIntermediateDirectories:false)
        defer { if !adopted { try? fm.removeItem(at:folder) } }
        for (index,entry) in sample.entries.enumerated() {
            var part = Part()
            switch entry {
            case let .file(url):
                allRaw = false
                let info = try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.isDirectoryKey,.fileSizeKey,.contentTypeKey,.contentModificationDateKey])
                let name = url.lastPathComponent
                guard !name.isEmpty, name != ".", name != ".." else { throw ClipError.unsupported }
                labels.append(name)
                part.kind = .file
                if info.isDirectory == true || info.isSymbolicLink == true {
                    part.reference = url.path
                } else {
                    guard info.isRegularFile == true, let bytes = info.fileSize else { throw ClipError.unsupported }
                    guard Int64(bytes) <= cap-total else { throw ClipError.tooLarge }
                    let nameInCache = "\(index)/\(name)"
                    let copy = folder.appendingPathComponent(nameInCache)
                    try fm.createDirectory(at:copy.deletingLastPathComponent(),withIntermediateDirectories:true)
                    try fm.copyItem(at:url,to:copy)
                    let after = try url.resourceValues(forKeys:[.fileSizeKey,.contentModificationDateKey])
                    let result = try copy.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey])
                    guard result.isRegularFile == true, result.isSymbolicLink != true, result.fileSize == bytes, after.fileSize == bytes,
                          after.contentModificationDate == info.contentModificationDate else { throw ClipError.changed }
                    part.file = nameInCache
                    total += Int64(bytes)
                    let kind = Kind.from(info.contentType ?? UTType(filenameExtension:url.pathExtension))
                    if [.video,.image,.audio,.pdf].contains(kind) { part.kind = kind }
                }
            case let .values(reps,text):
                var priority = -1
                for (number,rep) in reps.enumerated() {
                    let (identifier,data) = rep
                    total += Int64(data.count)
                    guard total <= cap else { throw ClipError.tooLarge }
                    hash.update(data:Data("\(index):\(identifier):\(data.count):".utf8))
                    hash.update(data:data)
                    let type = UTType(identifier)
                    let kind = Kind.from(type)
                    let ext = type?.preferredFilenameExtension ?? "bin"
                    let path = "clip-\(index+1)-\(number+1).\(ext)"
                    try data.write(to:folder.appendingPathComponent(path))
                    part.representations.append(Representation(type:identifier,file:path))
                    let order = [Kind.other,.text,.link,.pdf,.image,.audio,.video].firstIndex(of:kind) ?? 0
                    if order > priority {
                        priority = order
                        part.kind = kind
                        part.preview = path
                    }
                }
                if !text.isEmpty {
                    texts.append(text)
                    if [.text,.link,.other].contains(part.kind) {
                        let scheme = URL(string:text)?.scheme?.lowercased()
                        part.kind = ["https","http"].contains(scheme ?? "") ? .link : .text
                    }
                }
            }
            parts.append(part)
        }
        var next = state
        let digest = allRaw ? Data(hash.finalize()).base64EncodedString() : nil
        if let digest, let index = next.clips.firstIndex(where:{ $0.digest == digest }) {
            var existing = next.clips.remove(at:index)
            existing.historyHidden = nil
            existing.date = now
            existing.source = sample.source
            existing.bundle = sample.bundle
            existing.expires = nil
            next.clips.insert(existing,at:0)
            try commit(next,now:now,keeping:existing.id)
            return existing
        }
        let combined = texts.joined(separator:"\n")
        let clip = Clip(id:id,date:now,source:sample.source,bundle:sample.bundle,
                        title:labels.joined(separator:" · "),text:String(combined.prefix(65536)),parts:parts,bytes:total,digest:digest)
        next.clips.insert(clip,at:0)
        do {
            try commit(next,now:now,keeping:id)
        } catch {
            adopted = state.clips.contains { $0.id == id }
            throw error
        }
        adopted = true
        return clip
    }
}

// 关闭期间不读取剪贴板。首次启用、恢复和应用启动都从当时的版本号开始监听。
final class Monitor {
    let board: NSPasteboard
    private var last: Int?
    init(board: NSPasteboard) { self.board = board }
    func changed(settings: Settings) -> Bool {
        guard settings.listening else { last = nil; return false }
        let current = board.changeCount
        defer { last = current }
        return last != nil && last != current
    }
    func reset(settings: Settings) { last = settings.listening ? board.changeCount : nil }
}
