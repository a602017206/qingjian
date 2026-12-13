import AppKit
import Combine

enum Page { case history, settings, preview, organize, compose }

final class Model: ObservableObject {
    @Published private(set) var state: State
    @Published var page: Page = .history
    @Published var query = ""
    @Published var filter: Kind?
    @Published var pinnedOnly = false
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
            (!pinnedOnly || (clip.pinned && (group == nil || clip.group == group))) &&
            (filter == nil || clip.kind == filter || (filter == .file && clip.parts.contains { $0.file != nil || $0.reference != nil })) &&
            (needle.isEmpty || [clip.title,clip.alias ?? "",clip.group ?? "",clip.text,clip.source,clip.bundle,t(clip.kind.rawValue)].contains {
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
    private func perform(size:Int = 0, _ body: @escaping (History) throws -> Void, finish: ((Bool)->Void)? = nil) {
        pending += 1
        queuedBytes += size
        worker.async { [self] in
            let result = Result { try body(history) }
            let updated = history.state
            DispatchQueue.main.async { [self] in
                let old = settings
                let preview = page == .preview ? selected.first?.id : nil
                state = updated
                if let group, !groups.contains(group) { self.group = nil }
                if (page == .compose || page == .organize) && !valid(actionClips) { back(); notify("missing") }
                if let preview, !updated.clips.contains(where:{$0.id == preview}) { page = .history }
                let ids = Set(updated.clips.map(\.id))
                selection.removeAll { !ids.contains($0) }
                if old != settings {
                    monitor.reset(settings:settings)
                    recordingLastTick = settings.listening
                    onSettings?()
                }
                pending -= 1
                queuedBytes -= size
                switch result {
                case .success: finish?(true)
                case .failure(let error): report(error); finish?(false)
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
        guard state.clips.contains(where:{ ($0.expiration(settings) ?? .distantFuture) <= now }) else { return }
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
    func resetFilters() { group = nil; query = ""; pinnedOnly = false; filter = nil; selection = [] }
    func pick(_ id: UUID, extend: Bool = false) {
        if extend {
            if selection.isEmpty, let first = visible.first?.id { selection = [first] }
            if selection.contains(id) { selection.removeAll { $0 == id } } else { selection.append(id) }
        } else { selection = [id] }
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
    func remove(_ ids:Set<UUID>) { perform { try $0.remove(ids) } }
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
            pinnedOnly = true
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
