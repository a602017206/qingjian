import SwiftUI
import UniformTypeIdentifiers

extension Clip {
    var canDragFile: Bool {
        parts.count == 1 && (parts[0].file != nil || [.image,.video,.audio,.pdf].contains(kind))
    }
    func dragItem(_ root:URL) -> NSItemProvider {
        guard canDragFile, let url = previewURL(root), FileManager.default.fileExists(atPath:url.path) else {
            return NSItemProvider()
        }
        let provider = NSItemProvider(object:url as NSURL)
        provider.suggestedName = url.lastPathComponent
        if let type = UTType(filenameExtension:url.pathExtension) {
            provider.registerFileRepresentation(forTypeIdentifier:type.identifier,fileOptions:[],visibility:.all) { finish in
                finish(url,false,nil)
                return nil
            }
            // 图片编辑器和网页上传控件可能只接受图片字节，不接受文件路径。
            if kind == .image {
                provider.registerDataRepresentation(forTypeIdentifier:type.identifier,visibility:.all) { finish in
                    do { finish(try Data(contentsOf:url,options:.mappedIfSafe),nil) }
                    catch { finish(nil,error) }
                    return nil
                }
            }
        }
        return provider
    }
}

// 单文件预览保留系统拖放，标题栏和普通卡片通过面板内手势直接收藏。
private struct MediaDrag:ViewModifier {
    let model:Model
    let clip:Clip
    @ViewBuilder func body(content:Content) -> some View {
        if clip.canDragFile { content.onDrag { model.beginCardDrag(clip) } }
        else { content }
    }
}

struct Card: View {
    @ObservedObject var model: Model
    let clip: Clip
    let index: Int
    let active: Bool
    @SwiftUI.State private var hover = false
    @GestureState private var dragging = false

    private var localDrag:some Gesture {
        DragGesture(minimumDistance:5,coordinateSpace:.global)
            .updating($dragging) { _,state,_ in state = true }
            .onChanged { value in
                let zone = model.boardZone(at:value.location)
                if model.hoveredZone != zone { model.hoveredZone = zone }
            }
            .onEnded { value in model.finishDrag(clip,at:value.location) }
    }

    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:8) {
                Image(systemName:clip.kind.symbol).font(.title3)
                VStack(alignment:.leading,spacing:1) {
                    Text(clip.alias ?? model.t(clip.kind.rawValue)).font(.headline).lineLimit(1)
                    Text([clip.group,clip.source.isEmpty ? model.t("unknown") : clip.source].compactMap{$0}.joined(separator:" · ")).font(.caption).opacity(0.86).lineLimit(1)
                }
                Spacer(minLength:1)
                let labels = model.state.boards.filter { clip.boardIDs.contains($0.id) && model.tab != .board($0.id) }
                if !labels.isEmpty {
                    HStack(spacing:-2) {
                        ForEach(labels.prefix(3)) { board in
                            Circle().fill(board.tint).frame(width:11,height:11).overlay(Circle().stroke(.white,lineWidth:1.3))
                        }
                    }.help(labels.map(\.name).joined(separator:" · "))
                }
                if clip.pinned || hover {
                    Button { model.togglePin([clip]) } label: {
                        Image(systemName:clip.pinned ? "pin.fill" : "pin").frame(width:22,height:28)
                    }.buttonStyle(.plain).help(model.t(clip.pinned ? "unpin" : "pin"))
                } else if index < 9 {
                    Text("⌘\(index + 1)").font(.caption.weight(.semibold)).padding(.horizontal,6).padding(.vertical,3)
                        .background(.white.opacity(0.19),in:RoundedRectangle(cornerRadius:5))
                }
            }.padding(.horizontal,13).frame(height:53).foregroundStyle(.white).background(clip.kind.tint.gradient)
            GeometryReader { proxy in
                Group {
                    if [.image,.video].contains(clip.kind), let url = clip.previewURL(model.root) {
                        Artwork(url:url,kind:clip.kind)
                    } else if !clip.text.isEmpty && [.text,.link].contains(clip.kind) {
                        Text(clip.text.prefix(380))
                            .font(.system(size:clip.text.count < 42 ? 18 : 14,weight:clip.text.count < 42 ? .medium : .regular))
                            .foregroundStyle(clip.kind == .link ? clip.kind.tint : Color.primary)
                            .lineSpacing(3).multilineTextAlignment(.leading).lineLimit(6)
                            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).padding(14)
                    } else {
                        VStack(spacing:11) {
                            Image(systemName:clip.kind.symbol).font(.system(size:38)).foregroundStyle(clip.kind.tint)
                            Text(clip.title.isEmpty ? model.t(clip.kind.rawValue) : clip.title)
                                .font(.body.weight(.medium)).lineLimit(3).multilineTextAlignment(.center)
                            if clip.parts.count > 1 { Text("\(clip.parts.count) " + model.t("files")).font(.caption).foregroundStyle(.secondary) }
                        }.padding(.horizontal,10)
                    }
                }.frame(width:proxy.size.width,height:proxy.size.height).clipped()
                    .modifier(MediaDrag(model:model,clip:clip))
            }
            Divider()
            HStack(spacing:5) {
                if clip.directoryOnly { Image(systemName:"link").help(model.t("reference")) }
                if !clip.title.isEmpty && [.video,.image].contains(clip.kind) {
                    Text(clip.title).lineLimit(1).truncationMode(.middle)
                } else {
                    Text(clip.date,style:Calendar.current.isDateInToday(clip.date) ? .time : .date)
                }
                Spacer(minLength:1)
                Text(model.bytes(clip.bytes)).lineLimit(1).fixedSize()
            }.font(.caption).foregroundStyle(.secondary).padding(.horizontal,12).frame(height:31)
        }
        .frame(width:222,height:236)
        .background(Color(nsColor:.textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius:13,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:16,style:.continuous).inset(by:-3).strokeBorder(active ? Color.accentColor : .clear,lineWidth:2.5))
        .shadow(color:.black.opacity(hover ? 0.18 : 0.09),radius:hover ? 6 : 3,y:2)
        .padding(4).contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture(count:2) { model.doubleClick(clip) }
        .onTapGesture {
            NSApp.keyWindow?.makeFirstResponder(nil)
            let flags = NSEvent.modifierFlags
            model.pick(clip.id,extend:flags.contains(.command),range:flags.contains(.shift))
        }
        .simultaneousGesture(localDrag)
        .onChange(of:dragging) { active in if !active { model.hoveredZone = nil } }
        .opacity(dragging ? 0.72 : 1)
        .help(model.t(clip.canDragFile ? "dragFile" : "dragBoard"))
        .contextMenu { Actions(model:model,clips:active ? model.selected : [clip]) }
        .accessibilityLabel(model.t(clip.kind.rawValue) + " " + (clip.title.isEmpty ? String(clip.text.prefix(100)) : clip.title))
    }
}

struct Actions: View {
    @ObservedObject var model: Model
    let clips: [Clip]
    var body: some View {
        Button(model.t("use")) { model.use(clips,direct:false) }
        if !model.targetName.isEmpty && model.settings.direct && AXIsProcessTrusted() {
            Button(model.t("send") + " " + model.targetName) { model.use(clips) }
        }
        if clips.canCompose {
            Button(model.t(clips.count > 1 ? "join" : (clips.first?.kind == .image ? "ocr" : "editCopy")) + "    ⌘E") {
                model.startAction(.compose,clips)
            }
        }
        if clips.allSatisfy({ !$0.text.isEmpty }) {
            Button(model.t("plain")) { model.use(clips,plain:true,direct:false) }
        }
        Divider()
        if let first = clips.first, clips.count == 1 {
            Button(model.t("view")) { model.pick(first.id); model.page = .preview }
        }
        Menu(model.t("addToBoard")) {
            ForEach(model.state.boards) { board in
                let added = clips.allSatisfy { $0.boardIDs.contains(board.id) }
                Button { model.add(Set(clips.map(\.id)),to:board) } label: {
                    Label(board.name,systemImage:added ? "checkmark" : "circle.fill").foregroundStyle(board.tint)
                }.disabled(added)
            }
            if !model.state.boards.isEmpty { Divider() }
            Button(model.t("newBoard")) { model.editBoard(adding:clips) }
        }
        if clips.count == 1 {
            Button(model.t("rename") + "    ⌘R") { model.startAction(.rename,clips) }
        }
        Button(model.t("organize")) { model.startAction(.organize,clips) }
        Button(model.t(clips.allSatisfy(\.pinned) ? "unpin" : "pin")) { model.togglePin(clips) }
        if model.tab == .history {
            Menu(model.t("deadline")) {
                ForEach([0,60,1440,10080,43200],id:\.self) { n in
                    Button(model.t([0:"default",60:"hour",1440:"day",10080:"week",43200:"month"][n]!)) {
                        model.deadline(clips,minutes:n)
                    }
                }
            }
        }
        Divider()
        Button(model.t(model.tab == .history ? "remove" : "removeHere") + "    ⌫",role:.destructive) {
            model.remove(Set(clips.map(\.id)))
        }
    }
}
