import Foundation
import CryptoKit

// 只生成隔离的测试历史，不访问用户的剪贴板和随贴目录。
@main
struct DirectPasteSamples {
    static func main() throws {
        let args = CommandLine.arguments
        let home = URL(fileURLWithPath:args[1]).standardizedFileURL
        let root = home.appendingPathComponent("Library/Application Support/Suitie/History")
        guard home.lastPathComponent.hasPrefix("suitie-direct-"),
              !FileManager.default.fileExists(atPath:root.path) else { throw ClipError.storage }
        let image = try Data(contentsOf:URL(fileURLWithPath:args[2]))
        let movie = URL(fileURLWithPath:args[3]).absoluteURL
        let content = try Data(contentsOf:movie)
        let text = Data("随贴测试 · 中文、English 123".utf8)
        let store = try History(root:root)
        for entry in [Sample.Entry.file(movie),.values([("public.png",image)],""),.values([("public.utf8-plain-text",text)],String(decoding:text,as:UTF8.self))] {
            try store.insert(Sample(entries:[entry],source:"本地测试样本",bundle:"app.suitie.fixture"))
        }
        precondition(!store.state.settings.introduced && !store.state.settings.recording)
        precondition(store.state.clips.map(\.kind) == [.text,.image,.video])
        for (key,data) in [("text",text),("png",image),("mp4",content)] {
            let hash = SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()
            print(key,data.count,hash)
        }
    }
}
