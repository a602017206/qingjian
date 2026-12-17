import SwiftUI
import ApplicationServices
import ServiceManagement

struct Preferences: View {
    @ObservedObject var model: Model
    @SwiftUI.State private var draft: Settings
    @SwiftUI.State private var duration: Int
    @SwiftUI.State private var minutes: String
    @SwiftUI.State private var capacity: String
    @SwiftUI.State private var confirm = false
    @SwiftUI.State private var choosingApps = false
    @SwiftUI.State private var loginEnabled: Bool
    @SwiftUI.State private var needsApproval: Bool
    @SwiftUI.State private var trusted = AXIsProcessTrusted()
    private static let options = [60,1440,10080,43200,0,-1]
    init(model:Model) {
        self.model = model
        let login = Bundle.main.bundleIdentifier == nil ? nil : SMAppService.mainApp.status
        _loginEnabled = .init(initialValue:login == .enabled || login == .requiresApproval)
        _needsApproval = .init(initialValue:login == .requiresApproval)
        let s = model.settings
        _draft = .init(initialValue:s)
        _duration = .init(initialValue:Self.options.contains(s.minutes) ? s.minutes : -1)
        _minutes = .init(initialValue:String(max(1,s.minutes)))
        _capacity = .init(initialValue:String(s.capacityMB))
    }
    private func t(_ key:String) -> String { Words.get(key,draft.traditional) }
    private func save() {
        guard let mb = Int(capacity), (1...102400).contains(mb),
              let count = duration == -1 ? Int(minutes) : duration, ((duration == 0 ? 0 : 1)...5256000).contains(count) else {
            model.notify("badSettings"); return
        }
        draft.minutes = count
        draft.capacityMB = mb
        draft.introduced = true
        if !draft.recording || !model.settings.recording { draft.pauseUntil = nil }
        if model.state.total > Int64(mb)*1024*1024 ||
            model.state.clips.contains(where:{ ($0.expiration(draft) ?? .distantFuture) <= Date() }) {
            confirm = true
        } else { apply() }
    }
    private func apply() {
        model.configure(draft) {
            if Bundle.main.bundleIdentifier != nil {
                let service = SMAppService.mainApp
                let wasEnabled = service.status == .enabled || service.status == .requiresApproval
                if wasEnabled != loginEnabled {
                    do {
                        if loginEnabled { try service.register() } else { try service.unregister() }
                    } catch { model.notify("loginFail"); return }
                    needsApproval = service.status == .requiresApproval
                    if needsApproval { model.notify("loginApproval"); return }
                }
            }
            model.page = .history
        }
    }
    var body: some View {
        VStack(spacing:0) {
            HStack {
                Label(t("settings"),systemImage:"gearshape").font(.title2.bold())
                Spacer()
                Button(t("cancel")) { model.back() }
                Button(t("save"),action:save).buttonStyle(.borderedProminent).disabled(model.changing)
            }.padding(18)
            Divider()
            Form {
                Section(t("system")) {
                    Toggle(t("start"),isOn:$draft.recording)
                    Toggle(t("login"),isOn:$loginEnabled)
                    if needsApproval { Button(t("loginApproval")) { SMAppService.openSystemSettingsLoginItems() } }
                    Toggle(t("menuBarIcon"),isOn:$draft.showsMenuBarIcon)
                    Text(t("dockHint")).font(.caption).foregroundStyle(.secondary)
                    Picker(t("shortcut"),selection:$draft.shortcut) {
                        ForEach(Settings.shortcuts.indices,id:\.self) { i in Text(Settings.shortcuts[i]).tag(i) }
                    }
                    Toggle(t("direct"),isOn:$draft.direct)
                    if draft.direct {
                        HStack {
                            Text(t("accessHint")).font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            if trusted {
                                Label(t("accessOK"),systemImage:"checkmark.circle").foregroundStyle(.green)
                            } else {
                                Button(t("access")) { trusted = PasteAccess.request() }
                            }
                        }
                    }
                    Picker(t("language"),selection:$draft.traditional) {
                        Text(t("simple")).tag(false)
                        Text(t("traditional")).tag(true)
                    }
                }
                Section(t("rules")) {
                    Picker(t("deadline"),selection:$duration) {
                        ForEach(Self.options,id:\.self) { n in
                            Text(t([60:"hour",1440:"day",10080:"week",43200:"month",0:"forever",-1:"custom"][n]!)).tag(n)
                        }
                    }
                    if duration == -1 { TextField(t("minutes"),text:$minutes).multilineTextAlignment(.trailing) }
                    LabeledContent(t("capacity")) {
                        Text(model.bytes(model.state.total) + " /").foregroundStyle(.secondary)
                        TextField("",text:$capacity).frame(width:80).multilineTextAlignment(.trailing)
                        Text("MB")
                    }
                    Text(t("limitHint")).font(.caption).foregroundStyle(.secondary)
                }
                Section(t("imageText")) {
                    Toggle(t("indexImageText"),isOn:$draft.indexesImageText)
                    Text(t("indexImageTextHint")).font(.caption).foregroundStyle(.secondary)
                }
                Section(t("excluded")) {
                    HStack {
                        Button(t("chooseExcludedApps")) { choosingApps = true }
                        Text("\(t("selected")) \(draft.selectedExcludedApps.count) \(t("items"))")
                            .foregroundStyle(.secondary)
                    }
                    TextField(t("manualExcludedApps"),text:$draft.excluded,prompt:Text(t("excludedHint")))
                    Text(t("privacy")).font(.caption).foregroundStyle(.secondary)
                }
            }.formStyle(.grouped)
            .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in trusted = AXIsProcessTrusted() }
            if !model.message.isEmpty { Text(model.message).foregroundStyle(.secondary).padding(.bottom,8) }
        }.sheet(isPresented:$choosingApps) {
            ExcludedAppsPicker(selection:draft.selectedExcludedApps,traditional:draft.traditional) {
                draft.setSelectedExcludedApps(Array($0))
            }
        }.alert(t("cleanup"),isPresented:$confirm) {
            Button(t("save"),role:.destructive,action:apply)
            Button(t("cancel"),role:.cancel) {}
        } message: { Text(t("removeWarning")) }
    }
}
