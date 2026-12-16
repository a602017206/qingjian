import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ExcludedApp: Identifiable, Sendable {
    let id: String
    let name: String
    let url: URL?

    static func read(_ url: URL) -> Self? {
        guard url.pathExtension.lowercased() == "app", let app = Bundle(url:url),
              let bundleID = app.bundleIdentifier, !bundleID.isEmpty else { return nil }
        let name = (app.object(forInfoDictionaryKey:"CFBundleDisplayName") as? String) ??
                   (app.object(forInfoDictionaryKey:"CFBundleName") as? String) ??
                   url.deletingPathExtension().lastPathComponent
        return Self(id:bundleID.lowercased(),name:name,url:url)
    }

    // 只扫描常用应用目录，不遍历整台电脑，也不进入应用包。
    static func installed() -> [Self] {
        let files = FileManager.default
        let roots = files.urls(for:.applicationDirectory,in:[.localDomainMask,.userDomainMask]) +
            [URL(fileURLWithPath:"/System/Applications",isDirectory:true),
             URL(fileURLWithPath:"/System/Library/CoreServices/Applications",isDirectory:true)]
        var byID: [String:Self] = [:]
        for root in roots {
            guard let children = files.enumerator(at:root,includingPropertiesForKeys:nil,
                options:[.skipsHiddenFiles,.skipsPackageDescendants]) else { continue }
            for case let url as URL in children where url.pathExtension.lowercased() == "app" {
                children.skipDescendants()
                if let application = read(url), byID[application.id] == nil {
                    byID[application.id] = application
                }
            }
        }
        return Array(byID.values)
    }
}

struct ExcludedAppsPicker: View {
    @Environment(\.dismiss) private var dismiss
    @SwiftUI.State private var selection: Set<String>
    @SwiftUI.State private var catalog: [ExcludedApp] = []
    @SwiftUI.State private var manuallyAdded: [String:ExcludedApp] = [:]
    @SwiftUI.State private var search = ""
    @SwiftUI.State private var loading = true
    @SwiftUI.State private var browsing = false
    @SwiftUI.State private var invalidApp = false
    private let traditional: Bool
    private let done: (Set<String>) -> Void

    init(selection:Set<String>,traditional:Bool,done:@escaping (Set<String>) -> Void) {
        _selection = .init(initialValue:selection)
        self.traditional = traditional
        self.done = done
    }
    private func t(_ key:String) -> String { Words.get(key,traditional) }
    private var results: [ExcludedApp] {
        var byID = Dictionary(uniqueKeysWithValues:catalog.map { ($0.id,$0) })
        byID.merge(manuallyAdded) { _,manual in manual }
        for id in selection where byID[id] == nil {
            byID[id] = ExcludedApp(id:id,name:id,url:nil)
        }
        let needle = search.trimmingCharacters(in:.whitespacesAndNewlines)
        return byID.values.filter {
            needle.isEmpty || $0.name.localizedCaseInsensitiveContains(needle) || $0.id.localizedCaseInsensitiveContains(needle)
        }.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }
    private func row(_ app:ExcludedApp) -> some View {
        let builtIn = Settings().blocks("",app.id)
        return Toggle(isOn:Binding(get:{ builtIn || selection.contains(app.id) },set:{ selected in
            if selected { selection.insert(app.id) } else { selection.remove(app.id) }
        })) {
            HStack {
                if let url = app.url {
                    Image(nsImage:NSWorkspace.shared.icon(forFile:url.path)).resizable().frame(width:24,height:24)
                } else {
                    Image(systemName:"app").frame(width:24,height:24)
                }
                VStack(alignment:.leading) {
                    Text(app.name)
                    Text(app.url == nil ? t("excludedUnavailableApp") : app.id).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if builtIn { Text(t("excludedSystemRule")).font(.caption).foregroundStyle(.secondary) }
            }
        }.toggleStyle(.checkbox).disabled(builtIn)
    }
    var body: some View {
        let visible = results
        VStack(alignment:.leading,spacing:12) {
            Text(t("excluded")).font(.headline)
            Text(t("excludedPickerHint")).font(.caption).foregroundStyle(.secondary)
            TextField(t("excludedSearch"),text:$search)
            List(visible) { app in row(app) }
                .overlay {
                    if visible.isEmpty {
                        if loading { ProgressView(t("excludedLoading")) }
                        else { Text(t("excludedNone")).foregroundStyle(.secondary) }
                    }
                }
            if invalidApp { Text(t("excludedInvalidApp")).foregroundStyle(.secondary) }
            HStack {
                Button(t("excludedBrowse")) { browsing = true }
                Spacer()
                Button(t("cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(t("done")) { done(selection); dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width:520,height:420)
        .task {
            catalog = await Task.detached(priority:.utility) { ExcludedApp.installed() }.value
            loading = false
        }
        .fileImporter(isPresented:$browsing,allowedContentTypes:[.applicationBundle]) { result in
            guard case .success(let url) = result else { return }
            let securityAccess = url.startAccessingSecurityScopedResource()
            defer { if securityAccess { url.stopAccessingSecurityScopedResource() } }
            guard let app = ExcludedApp.read(url) else { invalidApp = true; return }
            invalidApp = false
            manuallyAdded[app.id] = app
            if !Settings().blocks("",app.id) { selection.insert(app.id) }
            search = ""
        }
    }
}
