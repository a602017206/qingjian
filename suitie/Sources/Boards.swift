import SwiftUI

extension Board {
    static let colors:[Color] = [.yellow,.red,.blue,.green,.purple,.orange,.pink,.teal]
    static let colorKeys = ["yellow","red","blue","green","purple","orange","pink","teal"]
    var tint: Color { Self.colors[color] }
    static let dragType = "app.suitie.clipboard.card-drag"
}

enum BoardZone:Hashable {
    case strip, create, saved(UUID)
}
private struct BoardFrames:PreferenceKey {
    static let defaultValue:[BoardZone:CGRect] = [:]
    static func reduce(value:inout [BoardZone:CGRect],nextValue:()->[BoardZone:CGRect]) {
        value.merge(nextValue(),uniquingKeysWith:{ _,new in new })
    }
}
private extension View {
    func boardZone(_ zone:BoardZone) -> some View {
        background(GeometryReader { geometry in
            Color.clear.preference(key:BoardFrames.self,value:[zone:geometry.frame(in:.global)])
        })
    }
}

struct BoardStrip: View {
    @ObservedObject var model:Model
    @SwiftUI.State private var hovered:ShelfTab?
    @SwiftUI.State private var dropTarget:UUID?
    @SwiftUI.State private var overPlus = false

    @SwiftUI.State private var tabWidth:CGFloat?

    private func tab(_ id:ShelfTab,_ label:String,symbol:String? = nil,color:Color? = nil) -> some View {
        let active = model.tab == id
        let receiving = dropTarget.map { id == .board($0) } == true || model.hoveredBoard == id
        return Button {
            NSApp.keyWindow?.makeFirstResponder(nil)
            model.switchTab(id)
        } label: {
            HStack(spacing:6) {
                if let color { Circle().fill(color).frame(width:11,height:11).overlay(Circle().stroke(.black.opacity(0.12))) }
                if let symbol { Image(systemName:symbol) }
                Text(label).fontWeight(active ? .semibold : .regular).lineLimit(1).frame(maxWidth:150)
            }.padding(.horizontal,11).frame(height:30)
            .background(Capsule().fill(receiving ? Color.accentColor.opacity(0.19) : Color.primary.opacity(active ? 0.11 : hovered == id ? 0.055 : 0)))
            .overlay(Capsule().stroke(receiving ? Color.accentColor : .clear,lineWidth:2))
            .contentShape(Capsule())
        }.buttonStyle(.plain).id(id).help(label)
            .accessibilityAddTraits(active ? .isSelected : [])
            .onHover { over in hovered = over ? id : nil }
    }

    var body: some View {
        HStack(spacing:4) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:3) {
                        tab(.history,model.t("clipboardTab"),symbol:"clock.arrow.circlepath")
                        tab(.pinned,model.t("pinned"),symbol:"pin.fill")
                        ForEach(model.state.boards) { board in
                            tab(.board(board.id),board.name,color:board.tint)
                                .boardZone(.saved(board.id))
                                .contextMenu {
                                    Button(model.t("editBoard")) { model.editBoard(board) }
                                    Divider()
                                    Button(model.t("deleteBoard"),role:.destructive) { model.deletingBoard = board }
                                }
                                .onDrop(of:[Board.dragType],isTargeted:Binding(
                                    get:{ dropTarget == board.id },
                                    set:{ over in if over { dropTarget = board.id } else if dropTarget == board.id { dropTarget = nil } }
                                )) { model.dropCards($0,to:board) }
                        }
                    }.padding(.horizontal,2)
                        .background(GeometryReader { layout in
                            Color.clear.onAppear { tabWidth = layout.size.width }
                                .onChange(of:layout.size.width) { tabWidth = $0 }
                        })
                }.frame(maxWidth:tabWidth).frame(height:32)
                .boardZone(.strip)
                .onChange(of:model.tab) { id in proxy.scrollTo(id,anchor:.center) }
                .onAppear { proxy.scrollTo(model.tab,anchor:.center) }
            }
            let creating = overPlus || model.hoveredZone == .create
            Button { model.editBoard() } label: {
                Image(systemName:"plus").font(.system(size:16,weight:.medium)).frame(width:36,height:32)
                    .background(Capsule().fill(Color.accentColor.opacity(creating ? 0.19 : 0)))
                    .overlay(Capsule().strokeBorder(creating ? Color.accentColor : .clear,lineWidth:2))
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).help(model.t("newBoardDrag") + "  ⇧⌘N").accessibilityLabel(model.t("newBoard"))
                .boardZone(.create)
                .onDrop(of:[Board.dragType],isTargeted:$overPlus) { model.dropCards($0,to:nil) }
        }.onPreferenceChange(BoardFrames.self) { model.boardFrames = $0 }
    }
}

struct BoardEditor: View {
    @ObservedObject var model: Model
    @SwiftUI.State private var alias = ""
    @FocusState private var focused:Bool
    private var renaming:Bool { model.page == .rename }
    private var title:String {
        renaming ? "rename" : (model.state.boards.contains { $0.id == model.boardDraft.id } ? "editBoard" : "newBoard")
    }
    var body: some View {
        VStack(alignment:.leading,spacing:15) {
            Label(model.t(title),systemImage:renaming ? "pencil" : "tag").font(.title2.bold())
            TextField(model.t(renaming ? "aliasHint" : "untitled"),text:renaming ? $alias : $model.boardDraft.name)
                .textFieldStyle(.roundedBorder).controlSize(.large).focused($focused)
            if !renaming {
                HStack(spacing:12) {
                    ForEach(Board.colors.indices,id:\.self) { i in
                        Button { model.boardDraft.color = i } label: {
                            Circle().fill(Board.colors[i]).frame(width:23,height:23)
                                .overlay(Circle().stroke(.black.opacity(0.1)))
                                .overlay(Circle().stroke(model.boardDraft.color == i ? Board.colors[i] : .clear,lineWidth:2).padding(-4))
                        }.buttonStyle(.plain).accessibilityLabel(model.t(Board.colorKeys[i]))
                    }
                }.padding(.horizontal,5)
            }
            let valid = renaming ? alias.count <= 80 : model.boardDraft.name.count <= 40
            Text(!valid ? model.t("editLimit") : !model.message.isEmpty ? model.message : model.t(renaming ? "aliasHint" : model.actionClips.isEmpty ? "boardHint" : "newBoardHint"))
                .font(.callout).foregroundStyle(.secondary)
            Spacer(minLength:0)
            HStack {
                Spacer()
                Button(model.t("cancel")) { model.back() }
                Button(model.t("save")) {
                    if renaming { model.rename(alias) } else { model.saveBoard() }
                }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(!valid || model.pending > 0)
            }.controlSize(.large)
        }.padding(23).onAppear { alias = model.actionClips.first?.alias ?? ""; focused = true }
    }
}
