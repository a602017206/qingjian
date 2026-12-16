import SwiftUI

struct AppMark: View {
    let side: CGFloat
    var body: some View {
        Image(nsImage:NSApp.applicationIconImage).resizable().scaledToFit()
            .frame(width:side,height:side).accessibilityHidden(true)
    }
}

struct MainView: View {
    @ObservedObject var model: Model
    var body: some View {
        ZStack {
            Color(nsColor:.windowBackgroundColor)
            if model.page == .settings { Preferences(model:model) }
            else if model.page == .board || model.page == .rename { BoardEditor(model:model) }
            else if model.page == .organize { Organize(model:model,clips:model.actionClips) }
            else if model.page == .compose { Compose(model:model,clips:model.actionClips) }
            else if !model.settings.introduced { Welcome(model:model) }
            else if model.page == .preview,let clip = model.selected.first { Preview(model:model,clip:clip) }
            else { Shelf(model:model) }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
        .alert(model.t("clearConfirm"),isPresented:Binding(get:{model.deleteIDs != nil},set:{if !$0 { model.deleteIDs = nil }})) {
            Button(model.t("remove"),role:.destructive) { if let ids = model.deleteIDs { model.remove(ids,from:.history) } }
            Button(model.t("cancel"),role:.cancel) {}
        } message:{ Text(model.t("removeWarning")) }
        .alert(model.t("deleteBoard"),isPresented:Binding(get:{ model.deletingBoard != nil },set:{ if !$0 { model.deletingBoard = nil } }),presenting:model.deletingBoard) { board in
            Button(model.t("deleteBoard"),role:.destructive) { model.deleteBoard(board.id) }
            Button(model.t("cancel"),role:.cancel) {}
        } message: { board in Text(board.name + "\n" + model.t("deleteBoardHint")) }
    }

}

struct Shelf: View {
    @ObservedObject var model: Model
    @FocusState var focused: Bool
    private func t(_ key:String) -> String { model.t(key) }
    private var recording: String {
        if model.settings.recording && !model.settings.listening,let end = model.settings.pauseUntil {
            return t("paused") + " " + end.formatted(date:.omitted,time:.shortened)
        }
        return t(model.settings.listening ? "listening" : "off")
    }
    private func icon(_ name:String,_ title:String,_ action:@escaping ()->Void) -> some View {
        Button(action:action) { Image(systemName:name).frame(width:23,height:22).contentShape(Rectangle()) }
            .buttonStyle(.plain).help(t(title)).accessibilityLabel(t(title))
    }
    @ViewBuilder var bar: some View {
        HStack(spacing:12) {
            AppMark(side:31).help(t("name"))
            HStack(spacing:6) {
                Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                TextField(t("searchShort"),text:$model.query).help(t("search")).textFieldStyle(.plain).focused($focused)
                    .onSubmit { model.use() }
                if !model.query.isEmpty { icon("xmark.circle.fill","cancel") { model.query = "" } }
            }.padding(.horizontal,10).frame(minWidth:105,idealWidth:185,maxWidth:205,minHeight:30)
                .background(Color.primary.opacity(0.055),in:RoundedRectangle(cornerRadius:9))
            BoardStrip(model:model).frame(minWidth:105).layoutPriority(1)
            Spacer(minLength:0)
            Divider().frame(height:18)
            if model.pinnedOnly && !model.groups.isEmpty {
                Picker("",selection:$model.group) {
                    Text(t("groups")).tag(nil as String?)
                    ForEach(model.groups,id:\.self) { group in Text(group).tag(group as String?) }
                }.labelsHidden().frame(maxWidth:115).help(t("group"))
            }
            Picker("",selection:$model.filter) {
                Text(t("allTypes")).tag(nil as Kind?)
                ForEach(Kind.allCases,id:\.self) { kind in
                    Label(t(kind.rawValue),systemImage:kind.symbol).tag(kind as Kind?)
                }
            }.labelsHidden().frame(width:112)
            if model.pending > 0 { ProgressView().controlSize(.small).help(t("loading")) }
            icon("plus.square.on.square","manual") { model.onManual?() }
            Menu {
                Button(t(model.settings.recording ? "stop" : "start")) { model.enable(!model.settings.recording) }
                if model.settings.recording {
                    Button(t(model.settings.listening ? "pause" : "resume")) { model.togglePause() }
                }
                Divider()
                Button(t("clear"),role:.destructive) { model.deleteIDs = Set(model.state.clips.filter{!$0.protected && $0.inHistory}.map(\.id)) }
                    .disabled(!model.state.clips.contains{!$0.protected && $0.inHistory})
                Button(t("quit")) { model.onQuit?() }
            } label: {
                HStack(spacing:6) {
                    Circle().fill(model.settings.listening ? Color.green : Color.orange).frame(width:7,height:7)
                    Text(recording).font(.callout)
                }
            }.fixedSize().menuStyle(.borderlessButton)
            icon("gearshape","settings") { model.page = .settings }
            icon("xmark","hide") { model.onDismiss?() }
        }.padding(.horizontal,18).frame(height:58)
    }
    var body: some View {
        let list = model.visible
        let selected = model.selected
        let ids = Set(selected.map(\.id))
        VStack(spacing:0) {
            bar
            if list.isEmpty {
                VStack(spacing:10) {
                    if let board = model.currentBoard {
                        Image(systemName:"tag.fill").font(.system(size:33)).foregroundStyle(board.tint)
                        Text(board.name).font(.headline).lineLimit(1)
                        Text(t(model.query.isEmpty && model.filter == nil ? "emptyBoard" : "nothing")).foregroundStyle(.secondary)
                        Button(t("clipboardTab")) { model.resetFilters() }
                    } else {
                    Image(systemName:model.pinnedOnly ? "pin" : "square.stack.3d.up")
                        .font(.system(size:34)).foregroundStyle(.secondary)
                    Text(t(model.state.clips.isEmpty ? "empty" : "nothing")).font(.headline)
                    Text(t(model.pinnedOnly ? "emptyPins" : (model.settings.listening ? "emptyInfo" : "readHint"))).foregroundStyle(.secondary)
                    Button(t("manual")) { model.onManual?() }
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        LazyHStack(spacing:10) {
                            ForEach(Array(list.enumerated()),id:\.element.id) { index,clip in
                                Card(model:model,clip:clip,index:index,active:ids.contains(clip.id)).id(clip.id)
                            }
                        }.padding(.horizontal,14).padding(.vertical,8)
                    }
                    .onChange(of:model.selection) { ids in if let id = ids.last { proxy.scrollTo(id) } }
                    .onChange(of:list.first?.id) { id in if model.selection.isEmpty,let id { proxy.scrollTo(id,anchor:.leading) } }
                }.frame(maxHeight:.infinity)
            }
            Divider()
            HStack(spacing:13) {
                if !model.message.isEmpty {
                    Text(model.message).lineLimit(2)
                } else if model.keyUnavailable {
                    Button(t("keyBusy")) { model.page = .settings }.buttonStyle(.link)
                } else {
                    Text(model.shortcut).font(.callout.weight(.semibold)).padding(.horizontal,7).padding(.vertical,3)
                        .background(Color.primary.opacity(0.065),in:RoundedRectangle(cornerRadius:5))
                    Text(t("keys")).lineLimit(1).foregroundStyle(.secondary)
                }
                Spacer(minLength:0)
                if !selected.isEmpty {
                    if selected.count > 1 {
                        Text(t("selected") + " \(selected.count) " + t("items"))
                    } else {
                        icon("eye","view") { model.pick(selected[0].id); model.page = .preview }
                    }
                    Menu { Actions(model:model,clips:selected) } label:{ Image(systemName:"ellipsis.circle") }
                        .fixedSize().menuStyle(.borderlessButton).menuIndicator(.hidden).help(t("more"))
                    if model.settings.direct && !model.targetName.isEmpty && AXIsProcessTrusted() {
                        Button(t("send") + " " + model.targetName) { model.use() }.lineLimit(1).buttonStyle(.borderedProminent)
                        icon("doc.on.doc","use") { model.use(direct:false) }
                    } else {
                        if !model.settings.direct || !AXIsProcessTrusted() {
                            Button(t(model.settings.direct ? "grantDirect" : "enableDirect")) { model.page = .settings }
                                .buttonStyle(.link).help(t("accessHint"))
                        } else {
                            Text(t("noTargetHint")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Button(t("use")) { model.use(direct:false) }.buttonStyle(.borderedProminent)
                    }
                }
            }.padding(.horizontal,19).frame(height:48)
        }
        .onChange(of:model.searchToken) { _ in focused = true }
        .onChange(of:model.query) { _ in model.selection = [] }
        .onChange(of:model.group) { _ in model.selection = [] }
        .onChange(of:model.tab) { _ in focused = false }
        .onChange(of:model.filter) { _ in model.selection = [] }
    }
}
