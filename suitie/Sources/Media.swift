import SwiftUI
import AVKit
import PDFKit
import ImageIO

extension Kind {
    var symbol: String {
        switch self {
        case .text: return "text.alignleft"
        case .link: return "link"
        case .video: return "film"
        case .audio: return "waveform"
        case .pdf: return "doc.richtext"
        case .image: return "photo"
        case .file: return "doc.on.doc"
        case .other: return "square.stack"
        }
    }
    var tint: Color {
        switch self {
        case .text: return Color(red:0.17,green:0.37,blue:0.73)
        case .link: return Color(red:0.02,green:0.47,blue:0.45)
        case .video: return Color(red:0.44,green:0.27,blue:0.70)
        case .audio: return Color(red:0.69,green:0.19,blue:0.46)
        case .pdf: return Color(red:0.77,green:0.23,blue:0.22)
        case .image: return Color(red:0.11,green:0.49,blue:0.32)
        case .file: return Color(red:0.73,green:0.38,blue:0.11)
        case .other: return .gray
        }
    }
}

struct Artwork: View {
    let url: URL
    let kind: Kind
    var large = false
    @SwiftUI.State private var thumbnail: CGImage?
    @SwiftUI.State private var duration = ""
    var body: some View {
        GeometryReader { proxy in
          ZStack {
            if let thumbnail {
                Image(decorative:thumbnail,scale:1).resizable().aspectRatio(contentMode:large ? .fit : .fill)
            } else { Image(systemName:kind.symbol).font(.system(size:40)).foregroundStyle(kind.tint) }
            if kind == .video {
                Image(systemName:"play.circle.fill").font(.system(size:32)).foregroundStyle(.white).shadow(radius:6)
            }
        }
        .frame(width:proxy.size.width,height:proxy.size.height).clipped()
        .overlay(alignment:.bottomTrailing) {
            if !duration.isEmpty {
                Text(duration).font(.caption.monospacedDigit()).padding(4)
                    .foregroundStyle(.white).background(.black.opacity(0.65),in:RoundedRectangle(cornerRadius:4)).padding(7)
            }
        }
        }
        .task(id:url) {
            thumbnail = nil
            duration = ""
            let size = large ? 2400 : 550
            if kind == .video {
                let asset = AVURLAsset(url:url)
                let generator = AVAssetImageGenerator(asset:asset)
                generator.maximumSize = CGSize(width:size,height:size)
                generator.appliesPreferredTrackTransform = true
                if let seconds = try? await asset.load(.duration).seconds, seconds.isFinite && seconds >= 0 && seconds < 1e9 {
                    duration = String(format:"%d:%02d",Int(seconds)/60,Int(seconds)%60)
                }
                let frame = try? await generator.image(at:.zero)
                if !Task.isCancelled { thumbnail = frame?.image }
            } else {
                let frame = await Task.detached(priority:.utility) {
                    guard let src = CGImageSourceCreateWithURL(url as CFURL,nil) else { return nil as CGImage? }
                    return CGImageSourceCreateThumbnailAtIndex(src,0,[
                        kCGImageSourceCreateThumbnailFromImageAlways:true,
                        kCGImageSourceThumbnailMaxPixelSize:size,
                        kCGImageSourceCreateThumbnailWithTransform:true
                    ] as CFDictionary)
                }.value
                if !Task.isCancelled { thumbnail = frame }
            }
        }
    }
}

struct Playback: NSViewRepresentable {
    let url: URL
    func makeNSView(context:Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.player = AVPlayer(url:url)
        return view
    }
    func updateNSView(_ view:AVPlayerView,context:Context) {}
    static func dismantleNSView(_ view:AVPlayerView,coordinator:()) {
        view.player?.pause()
        view.player = nil
    }
}
struct DocumentPreview: NSViewRepresentable {
    let url: URL
    func makeNSView(context:Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.document = PDFDocument(url:url)
        return view
    }
    func updateNSView(_ view:PDFView,context:Context) {}
}

struct Preview: View {
    @ObservedObject var model: Model
    let clip: Clip
    var body: some View {
        VStack(spacing:12) {
            HStack {
                Button { model.back() } label: { Image(systemName:"chevron.left") }
                Label(clip.title.isEmpty ? model.t(clip.kind.rawValue) : clip.title,systemImage:clip.kind.symbol)
                    .font(.headline).lineLimit(1)
                Spacer()
                Text(model.bytes(clip.bytes)).foregroundStyle(.secondary)
                Button(model.t("use")) { model.use([clip],direct:false) }.buttonStyle(.borderedProminent)
            }
            Group {
                if let url = clip.previewURL(model.root), [.video,.audio].contains(clip.kind) { Playback(url:url) }
                else if let url = clip.previewURL(model.root), clip.kind == .image { Artwork(url:url,kind:clip.kind,large:true) }
                else if let url = clip.previewURL(model.root), clip.kind == .pdf { DocumentPreview(url:url) }
                else {
                    ScrollView {
                        VStack(alignment:.leading,spacing:12) {
                            if !clip.text.isEmpty {
                                Text(clip.text).textSelection(.enabled).font(.body).lineSpacing(4)
                                if clip.text.count == 65536 { Text(model.t("previewOnly")).foregroundStyle(.secondary) }
                            } else {
                                Text(clip.directoryOnly ? model.t("reference") : model.t("filesHint")).foregroundStyle(.secondary)
                                ForEach(clip.parts.indices,id:\.self) { i in
                                    let part = clip.parts[i]
                                    let label = part.reference ?? part.file ?? part.preview ?? ""
                                    Label(URL(fileURLWithPath:label).lastPathComponent,systemImage:part.kind.symbol)
                                }
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading).padding()
                    }
                }
            }.id(clip.id).frame(maxWidth:.infinity,maxHeight:.infinity)
            .background(Color(nsColor:.textBackgroundColor),in:RoundedRectangle(cornerRadius:12)).clipShape(RoundedRectangle(cornerRadius:12))
            HStack {
                Text(clip.source)
                Text(clip.date,style:.date)
                Spacer()
                if model.tab == .history, let deadline = clip.historyExpiration(model.settings) {
                    Text(model.t("expire") + " " + deadline.formatted(date:.abbreviated,time:.shortened))
                } else { Text(model.t(model.tab == .history ? "forever" : "permanent")) }
            }.foregroundStyle(.secondary)
        }.padding(18)
    }
}
