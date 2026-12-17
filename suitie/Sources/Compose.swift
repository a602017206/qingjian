import SwiftUI
import Vision
import ImageIO

extension Array where Element == Clip {
    var canCompose: Bool {
        !isEmpty && (count == 1 && first?.kind == .image || allSatisfy { !$0.text.isEmpty })
    }
}

enum Extract {
    static func recognize(_ url:URL) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        let supported = Set(try request.supportedRecognitionLanguages())
        let languages = ["zh-Hans","zh-Hant","en-US"].filter { supported.contains($0) }
        if !languages.isEmpty { request.recognitionLanguages = languages }
        // 保留图片方向，限制超大图片识别时的解码开销。不改动历史中的原图。
        guard let source = CGImageSourceCreateWithURL(url as CFURL,nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source,0,[
                kCGImageSourceCreateThumbnailFromImageAlways:true,
                kCGImageSourceCreateThumbnailWithTransform:true,
                kCGImageSourceThumbnailMaxPixelSize:6000
              ] as CFDictionary) else { throw ClipError.unsupported }
        try VNImageRequestHandler(cgImage:image,options:[:]).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator:"\n")
    }
}

struct Compose: View {
    @ObservedObject var model:Model
    let clips:[Clip]
    @SwiftUI.State private var text = ""
    @SwiftUI.State private var loading = true
    @SwiftUI.State private var failure = ""
    @FocusState private var editing: Bool
    var body: some View {
        let image = clips.count == 1 && clips.first?.kind == .image
        VStack(alignment:.leading,spacing:15) {
            HStack {
                Label(model.t(image ? "ocr" : (clips.count > 1 ? "join" : "editCopy")),systemImage:image ? "text.viewfinder" : "square.and.pencil")
                    .font(.title2.bold())
                Spacer()
                Button(model.t("cancel")) { model.back() }
            }
            ZStack {
                RoundedRectangle(cornerRadius:10).fill(Color(nsColor:.textBackgroundColor))
                if loading { ProgressView(model.t(image ? "ocrBusy" : "open")) }
                else if !failure.isEmpty { Text(model.t(failure)).foregroundStyle(.secondary) }
                else {
                    TextEditor(text:$text).font(.body).focused($editing).padding(10).disableAutocorrection(true)
                }
            }
            HStack {
                Text(model.message.isEmpty ? model.t("temporary") : model.message).font(.callout).foregroundStyle(.secondary)
                Spacer()
                if model.settings.direct && !model.targetName.isEmpty && AXIsProcessTrusted() {
                    Button(model.t("send") + " " + model.targetName) { model.sendEdited(text,direct:true) }.disabled(text.isEmpty)
                }
                Button(model.t("use")) { model.sendEdited(text,direct:false) }
                    .buttonStyle(.borderedProminent).disabled(text.isEmpty).keyboardShortcut(.return,modifiers:.command)
            }
        }.padding(20).task {
            let root = model.root
            let source = clips
            do {
                let value = try await Task.detached(priority:.userInitiated) { () throws -> String in
                    if image,let clip = source.first {
                        if let cached = clip.ocrText, !cached.isEmpty, cached.count < Clip.ocrIndexLimit { return cached }
                        guard let url = clip.previewURL(root) else { throw ClipError.missing }
                        return try Extract.recognize(url)
                    }
                    return try Writer.text(source,root:root)
                }.value
                if Task.isCancelled { return }
                text = value
                if value.isEmpty { failure = image ? "ocrFailed" : "missing" }
            } catch { failure = image ? "ocrFailed" : "missing" }
            loading = false
            editing = true
        }
    }
}

struct Organize: View {
    @ObservedObject var model:Model
    let clips:[Clip]
    @SwiftUI.State private var alias:String
    @SwiftUI.State private var group:String
    init(model:Model,clips:[Clip]) {
        self.model = model
        self.clips = clips
        _alias = .init(initialValue:clips.first?.alias ?? "")
        _group = .init(initialValue:Set(clips.map(\.group)).count == 1 ? clips.first?.group ?? "" : "")
    }
    var body: some View {
        let valid = group.count <= 40 && alias.count <= 80
        VStack(alignment:.leading,spacing:15) {
            HStack {
                Label(model.t("organize"),systemImage:"pin").font(.title2.bold())
                Spacer()
                Text("\(clips.count) " + model.t("items")).foregroundStyle(.secondary)
            }
            if clips.count == 1 {
                Text(model.t("alias")).font(.headline)
                TextField(model.t("aliasHint"),text:$alias).textFieldStyle(.roundedBorder)
            }
            Text(model.t("group")).font(.headline)
            HStack {
                TextField(model.t("groupHint"),text:$group).textFieldStyle(.roundedBorder)
                if !model.groups.isEmpty {
                    Menu {
                        ForEach(model.groups,id:\.self) { name in Button(name) { group = name } }
                    } label: { Image(systemName:"folder") }.fixedSize()
                }
            }
            Text(valid ? (model.message.isEmpty ? model.t("pinHint") : model.message) : model.t("lengthLimit"))
                .foregroundStyle(.secondary).font(.callout)
            Spacer(minLength:0)
            HStack {
                Spacer()
                Button(model.t("cancel")) { model.back() }
                Button(model.t("save")) { model.organize(alias:clips.count == 1 ? alias : nil,group:group) }
                    .buttonStyle(.borderedProminent).disabled(!valid || model.pending > 0).keyboardShortcut(.defaultAction)
            }
        }.padding(22).controlSize(.large)
    }
}
