import AppKit
import Combine

enum Page { case history, settings, preview, organize, compose, board, rename }

final class Model: ObservableObject {
    @Published private(set) var state: State
    @Published var page: Page = .history
    @Published var query = ""
    @Published var filter: Kind?
    @Published var tab = ShelfTab.history
    var pinnedOnly: Bool { tab == .pinned }
    @Published var boardDraft = Board(name:"",color:0)
    @Published var deletingBoard: Board?
    var tabs: [ShelfTab] { [.history,.pinned] + state.boards.map { .board($0.id) } }
    var currentBoard: Board? {
        if case let .board(id) = tab { return state.boards.first { $0.id == id } }
        return nil
    }
    @Published var group: String?
    private(set) var actionClips = [Clip]()
    var groups: [String] { Array(Set(state.clips.compactMap(\.group))).sorted { $0.localizedStandardCompare($1) == .orderedAscending } }
    @Published var selection = [UUID]()
    @Published var message = ""
    @Published var keyUnavailable = false
    @Published var pending = 0
    @Published var changing = false
    @Published var deleteIDs: Set<UUID>?
    @Published var targetName = ""
    @Published var searchToken = 0
    let root: URL
    let monitor: Monitor
    private let history: History
    private let worker = DispatchQueue(label:"app.suitie.history",qos:.userInitiated)
    private let ocrWorker = DispatchQueue(label:"app.suitie.image-text",qos:.utility)
    private var ocrRunning = false
    private var ocrSkipped = Set<UUID>()
    private var clearMessage: DispatchWorkItem?
    private var recordingLastTick = false
    private var sweeping = false
    private var queuedBytes = 0
    var onSettings: (() -> Void)?
    var onOutput: ((Bool,Int) -> Void)?
    var onDismiss: (() -> Void)?
    var onQuit: (() -> Void)?
    var settings: Settings { state.settings }
    var visible: [Clip] {
        let needle = query.trimmingCharacters(in:.whitespacesAndNewlines)
        return state.clips.filter { clip in
            tab.contains(clip) && (!pinnedOnly || group == nil || clip.group == group) &&
            (filter == nil || clip.kind == filter || (filter == .file && clip.parts.contains { $0.file != nil || $0.reference != nil })) &&
            (needle.isEmpty || (settings.indexesImageText && clip.ocrText?.localizedCaseInsensitiveContains(needle) == true) ||
             [clip.title,clip.alias ?? "",clip.group ?? "",clip.text,clip.source,clip.bundle,t(clip.kind.rawValue)].contains {
                $0.localizedCaseInsensitiveContains(needle)
            })
        }
    }
    var selected: [Clip] {
        let all = visible
        let ids = Dictionary(uniqueKeysWithValues:all.map { ($0.id,$0) })
        let picked = selection.compactMap { ids[$0] }
        return picked.isEmpty ? Array(all.prefix(1)) : picked
    }
    var shortcut: String { Settings.shortcuts[settings.shortcut] }
    var onManual: (() -> Void)?
    func t(_ key: String) -> String { Words.get(key,settings.traditional) }
    func bytes(_ n: Int64) -> String { n < 1024 ? String(n) + " " + t("bytes") : ByteCountFormatter.string(fromByteCount:n,countStyle:.binary) }

    init(root: URL, board: NSPasteboard) throws {
        self.root = root
        history = try History(root:root)
        try history.expire()
        state = history.state
        monitor = Monitor(board:board)
        monitor.reset(settings:settings)
        recordingLastTick = settings.listening
        scheduleOCR()
    }
    func notify(_ key: String,lasting: Bool = false) {
        message = t(key)
        clearMessage?.cancel()
        if !lasting {
            let work = DispatchWorkItem { [weak self] in self?.message = "" }
            clearMessage = work
            DispatchQueue.main.asyncAfter(deadline:.now()+4,execute:work)
        }
    }
    func report(_ error: Error) { notify((error as? ClipError ?? .storage).rawValue,lasting:true) }

    // 仅工作队列接触可变磁盘状态，发布到窗口的是写入已完成的快照。
    private func perform(size:Int = 0,quiet:Bool = false, _ body: @escaping (History) throws -> Void, finish: ((Bool)->Void)? = nil) {
        pending += 1
        queuedBytes += size
        worker.async { [self] in
            let result = Result { try body(history) }
            let updated = history.state
            DispatchQueue.main.async { [self] in
                let old = settings
                let preview = page == .preview ? selected.first?.id : nil
                state = updated
                if !tabs.contains(tab) { resetFilters() }
                if let group, !groups.contains(group) { self.group = nil }
                if (page == .compose || page == .organize || page == .rename) && !valid(actionClips) { back(); notify("missing") }
                if let preview, !visible.contains(where:{$0.id == preview}) { page = .history }
                let ids = Set(updated.clips.map(\.id))
                selection.removeAll { !ids.contains($0) }
                ocrSkipped.formIntersection(ids)
                if old != settings {
                    if old.indexesImageText != settings.indexesImageText { ocrSkipped.removeAll() }
                    monitor.reset(settings:settings)
                    recordingLastTick = settings.listening
                    onSettings?()
                }
                pending -= 1
                queuedBytes -= size
                switch result {
                case .success: finish?(true)
                case .failure(let error):
                    if !quiet { report(error) }
                    finish?(false)
                }
                scheduleOCR()
            }
        }
    }

    // 一次只识别一张，低优先级处理，并给新增剪贴记录的磁盘写入让路。
    private func scheduleOCR() {
        guard settings.indexesImageText,!ocrRunning,pending == 0 else { return }
        let now = Date()
        guard let clip = state.clips.first(where:{
            $0.ocrText == nil && !ocrSkipped.contains($0.id) && $0.canIndexImageText(settings,now:now)
        }), let url = clip.previewURL(root) else { return }
        ocrRunning = true
        ocrWorker.asyncAfter(deadline:.now()+0.15) { [weak self] in
            let value = try? Extract.recognize(url)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if let value,settings.indexesImageText {
                    perform(quiet:true,{ try $0.storeImageText(value,for:clip.id) }) { [weak self] saved in
                        guard let self else { return }
                        ocrRunning = false
                        if !saved { ocrSkipped.insert(clip.id) }
                    }
                } else {
                    ocrRunning = false
                    if value == nil { ocrSkipped.insert(clip.id) }
                    scheduleOCR()
                }
            }
        }
    }
    func configure(_ new: Settings, done: (() -> Void)? = nil) {
        guard !changing else { return }
        changing = true
        perform({ try $0.configure(new) }) { [weak self] success in
            self?.changing = false
            if success { done?() }
        }
    }
    func completeIntroduction(record:Bool,direct:Bool) {
        guard !settings.introduced else { return }
        var proposed = settings
        proposed.completeIntroduction(record:record,direct:direct)
        configure(proposed)
    }
    func enable(_ enabled: Bool) {
        var new = settings
        new.introduced = true
        new.recording = enabled
        new.pauseUntil = nil
        configure(new)
    }
    func togglePause() {
        var new = settings
        new.introduced = true
        new.pauseUntil = settings.listening ? Date().addingTimeInterval(900) : nil
        new.recording = true
        configure(new)
    }
    func sweep() {
        guard !sweeping else { return }
        let now = Date()
        guard state.clips.contains(where:{ ($0.historyExpiration(settings) ?? .distantFuture) <= now }) else { return }
        sweeping = true
        perform({ try $0.expire() }) { [weak self] _ in self?.sweeping = false }
    }
    func tick(source: String, bundle: String) {
        guard !changing else { return }
        if recordingLastTick != settings.listening {
            recordingLastTick = settings.listening
            objectWillChange.send()
        }
        if monitor.changed(settings:settings) { collect(source:source,bundle:bundle) }
    }
    func collect(source: String, bundle: String, manual:Bool = false) {
        guard pending < 12, queuedBytes < 96*1024*1024 else { notify("busy",lasting:true); return }
        do {
            guard let sample = try Reader.snapshot(monitor.board,source:source,bundle:bundle,settings:settings) else {
                if manual { notify("privateItem") }
                return
            }
            let size = sample.entries.reduce(0) { n, entry in
                if case .values(let reps,_) = entry { return n + reps.reduce(0){$0+$1.1.count} }
                return n
            }
            perform(size:size,{ try $0.insert(sample) }) { [weak self] ok in
                if ok && manual { self?.resetFilters(); self?.notify("picked") }
            }
        } catch {
            if manual || (error as? ClipError) != .unavailable { report(error) }
            else if #available(macOS 15.4,*),monitor.board.accessBehavior == .alwaysDeny { notify("denied",lasting:true) }
        }
    }
    func resetFilters() { group = nil; query = ""; tab = .history; filter = nil; selection = [] }
    func pick(_ id: UUID, extend: Bool = false, range: Bool = false) {
        if range {
            let all = visible.map(\.id)
            guard let end = all.firstIndex(of:id) else { return }
            let start = selection.first.flatMap { all.firstIndex(of:$0) } ?? 0
            selection = stride(from:start,through:end,by:end < start ? -1 : 1).map { all[$0] }
        } else if extend {
            if selection.isEmpty, let first = visible.first?.id { selection = [first] }
            if selection.contains(id) { selection.removeAll { $0 == id } } else { selection.append(id) }
        } else { selection = [id] }
    }
    func doubleClick(_ clip:Clip) {
        guard page == .history,deleteIDs == nil,visible.contains(where:{ $0.id == clip.id }) else { return }
        pick(clip.id)
        use([clip])
    }
    func move(_ delta:Int) {
        let all = visible
        guard !all.isEmpty else { return }
        let index = all.firstIndex { $0.id == selection.last } ?? 0
        pick(all[min(all.count-1,max(0,index+delta))].id)
    }
    func togglePin(_ clips:[Clip]) {
        let ids = Set(clips.map(\.id))
        let value = !clips.allSatisfy(\.pinned)
        perform { try $0.pin(ids,value:value) }
    }
    func deadline(_ clips:[Clip], minutes:Int) {
        let ids = Set(clips.map(\.id))
        perform { try $0.setDeadline(ids,minutes:minutes) }
    }
    func switchTab(_ next:ShelfTab) {
        group = nil
        selection = []
        tab = next
    }
    func cycle(_ step:Int) {
        let all = tabs
        let i = all.firstIndex(of:tab) ?? 0
        switchTab(all[(i + step + all.count) % all.count])
    }
    // 面板内按实际可见区域命中，避免滚出视口的标签遮住加号。
    var boardFrames:[BoardZone:CGRect] = [:]
    @Published var hoveredZone:BoardZone?
    var hoveredBoard:ShelfTab? {
        if case .saved(let id) = hoveredZone { return .board(id) }
        return nil
    }
    func boardZone(at point:CGPoint) -> BoardZone? {
        if boardFrames[.create]?.contains(point) == true { return .create }
        guard boardFrames[.strip]?.contains(point) == true else { return nil }
        for board in state.boards where boardFrames[.saved(board.id)]?.contains(point) == true {
            return .saved(board.id)
        }
        return nil
    }
    func finishDrag(_ clip:Clip,at point:CGPoint) {
        hoveredZone = nil
        guard page == .history,let zone = boardZone(at:point) else { return }
        let items = selected
        let clips = items.contains { $0.id == clip.id } ? items : [clip]
        guard valid(clips) else { notify("missing"); return }
        switch zone {
        case .create: editBoard(adding:clips)
        case .saved(let id):
            if let board = state.boards.first(where:{ $0.id == id }) { add(Set(clips.map(\.id)),to:board) }
        case .strip: break
        }
    }

    // 系统拖放只携带一次性随机标记，实际卡片标识始终留在本进程。
    private var cardDrag:(token:Data,ids:Set<UUID>)?
    func beginCardDrag(_ clip:Clip) -> NSItemProvider {
        let current = Set(selected.map(\.id))
        let ids:Set<UUID> = current.contains(clip.id) ? current : [clip.id]
        let token = Data(UUID().uuidString.utf8)
        cardDrag = (token,ids)
        let provider = clip.canDragFile && ids.count == 1 ? clip.dragItem(root) : NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier:Board.dragType,visibility:.all) { done in
            done(token,nil)
            return nil
        }
        return provider
    }
    func cancelCardDrag() { cardDrag = nil; hoveredZone = nil }
    func dropCards(_ items:[NSItemProvider],to board:Board?) -> Bool {
        guard let drag = cardDrag, let item = items.first(where:{ $0.hasItemConformingToTypeIdentifier(Board.dragType) }) else { return false }
        item.loadDataRepresentation(forTypeIdentifier:Board.dragType) { [weak self] data,_ in
            DispatchQueue.main.async {
                guard let self,self.cardDrag?.token == drag.token,self.page == .history else { return }
                self.cancelCardDrag()
                guard data == drag.token else { self.notify("dropFailed"); return }
                let clips = self.state.clips.filter { drag.ids.contains($0.id) }
                guard clips.count == drag.ids.count,self.valid(clips) else { self.notify("missing"); return }
                if let board { self.add(drag.ids,to:board) }
                else { self.editBoard(adding:clips) }
            }
        }
        return true
    }
    func editBoard(_ board:Board? = nil,adding clips:[Clip] = []) {
        boardDraft = board ?? Board(name:"",color:state.boards.count % 8)
        actionClips = clips
        message = ""
        page = .board
    }
    func saveBoard() {
        var board = boardDraft
        board.name = board.name.trimmingCharacters(in:.whitespacesAndNewlines)
        if board.name.isEmpty { board.name = t("untitled") }
        let ids = Set(actionClips.map(\.id))
        perform({ try $0.saveBoard(board,adding:ids) }) { [weak self] ok in
            guard let self,ok,page == .board else { return }
            back()
            resetFilters()
            switchTab(.board(board.id))
        }
    }
    func add(_ ids:Set<UUID>,to board:Board) {
        guard !ids.isEmpty else { return }
        perform({ try $0.add(ids,to:board.id) }) { [weak self] ok in
            if ok { self?.notify("addedToBoard") }
        }
    }
    func deleteBoard(_ id:UUID) { perform { try $0.deleteBoard(id) } }
    func rename(_ name:String) {
        guard let id = actionClips.first?.id else { return }
        perform({ try $0.rename(id,to:name.trimmingCharacters(in:.whitespacesAndNewlines)) }) { [weak self] ok in
            if ok && self?.page == .rename { self?.back() }
        }
    }
    func remove(_ ids:Set<UUID>,from scope:ShelfTab? = nil) {
        guard !ids.isEmpty else { return }
        let origin = scope ?? tab
        let list = visible
        let index = list.firstIndex { ids.contains($0.id) } ?? 0
        let oldSelection = selection
        let removedSelection = selected.contains { ids.contains($0.id) }
        perform({ try $0.remove(ids,from:origin) }) { [weak self] ok in
            guard let self,ok,tab == origin else { return }
            if page == .preview { back() }
            let remaining = visible
            if removedSelection && (selection.isEmpty || selection == oldSelection) {
                selection = remaining.isEmpty ? [] : [remaining[min(index,remaining.count-1)].id]
            }
            notify(origin == .history ? "historyRemoved" : "boardRemoved")
        }
    }
    func use(_ clips:[Clip]? = nil, plain:Bool = false, direct:Bool = true) {
        let clips = clips ?? selected
        guard !clips.isEmpty else { return }
        guard clips.allSatisfy({ ($0.expiration(settings) ?? .distantFuture) > Date() }) else {
            sweep(); notify("missing"); return
        }
        do {
            try Writer.copy(clips,root:root,to:monitor.board,plain:plain)
            monitor.reset(settings:settings)
            notify("copied")
            onOutput?(direct && settings.direct,monitor.board.changeCount)
        } catch { report(error) }
    }
    func valid(_ clips:[Clip]) -> Bool {
        let ids = Set(clips.map(\.id))
        return !ids.isEmpty && state.clips.filter {
            ids.contains($0.id) && ($0.expiration(settings) ?? .distantFuture) > Date()
        }.count == ids.count
    }
    func startAction(_ mode:Page,_ clips:[Clip]) {
        guard valid(clips) else { notify("missing"); return }
        actionClips = clips
        message = ""
        page = mode
    }
    func organize(alias:String?,group:String) {
        let ids = Set(actionClips.map(\.id))
        let name = group.trimmingCharacters(in:.whitespacesAndNewlines)
        perform({ try $0.organize(ids,alias:alias,group:name) }) { [weak self] ok in
            guard let self,ok,page == .organize else { return }
            resetFilters()
            tab = .pinned
            self.group = name.isEmpty ? nil : name
            back()
        }
    }
    func sendEdited(_ text:String,direct:Bool) {
        guard valid(actionClips) else { back(); notify("missing"); return }
        do {
            try Writer.writeText(text,to:monitor.board)
            monitor.reset(settings:settings)
            back()
            notify("copied")
            onOutput?(direct && settings.direct,monitor.board.changeCount)
        } catch { report(error) }
    }
    func back() {
        actionClips = []
        if page != .history { page = .history }
        else if !query.isEmpty { query = "" }
        else { onDismiss?() }
    }
}
