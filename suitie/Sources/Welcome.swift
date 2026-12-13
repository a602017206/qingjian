import SwiftUI
import ApplicationServices

enum PasteAccess {
    // 授权结果由系统提供。打开设置或弹出询问本身都不表示已经获得权限。
    static func request() -> Bool {
        if AXIsProcessTrusted() { return true }
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let allowed = AXIsProcessTrustedWithOptions([key:true] as CFDictionary)
        if !allowed, let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        return allowed
    }
    static func denied(_ board:NSPasteboard) -> Bool {
        if #available(macOS 15.4,*) { return board.accessBehavior == .alwaysDeny }
        return false
    }
}

struct Welcome: View {
    @ObservedObject var model: Model
    @SwiftUI.State private var trusted = AXIsProcessTrusted()
    @SwiftUI.State private var requested = false
    @SwiftUI.State private var record = false
    @SwiftUI.State private var denied = false
    private func t(_ key:String) -> String { model.t(key) }
    private func refresh() {
        trusted = AXIsProcessTrusted()
        denied = PasteAccess.denied(model.monitor.board)
        if denied { record = false }
    }
    private func heading(_ n:String,_ key:String) -> some View {
        HStack(spacing:10) {
            Text(n).font(.callout.bold()).frame(width:23,height:23)
                .background(Color.accentColor.opacity(0.12),in:Circle()).foregroundStyle(Color.accentColor)
            Text(t(key)).font(.headline)
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(spacing:14) {
                Image(systemName:"clipboard.fill").font(.system(size:34)).foregroundStyle(Color.accentColor.gradient)
                VStack(alignment:.leading,spacing:5) {
                    Text(t("welcome")).font(.title.bold())
                    if model.keyUnavailable { Text(t("welcomeConflict")).foregroundStyle(.secondary) }
                    else { (Text(t("welcomeIntro")) + Text(" " + model.shortcut + " ").bold() + Text(t("welcomeHelp"))).foregroundStyle(.secondary) }
                }
            }
            ScrollView {
                VStack(alignment:.leading,spacing:13) {
                    HStack {
                        heading("1","directStep")
                        Spacer()
                        if trusted {
                            Label(t("accessOK"),systemImage:"checkmark.circle.fill").foregroundStyle(.green).font(.callout)
                        } else {
                            Text(t(requested ? "accessPending" : "accessManual")).foregroundStyle(.secondary).font(.callout)
                        }
                    }
                    Text(t("directReason")).fixedSize(horizontal:false,vertical:true).lineSpacing(3)
                    if !trusted {
                        HStack {
                            Button(t("accessGo")) {
                                requested = true
                                trusted = PasteAccess.request()
                            }.buttonStyle(.borderedProminent)
                            if requested { Button(t("accessRefresh")) { refresh() } }
                        }
                    }
                    Text(t(trusted ? "readyDirect" : (requested ? "accessReturn" : "accessLater")))
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    Divider()
                    heading("2","recordStep")
                    Toggle(t("recordOptIn"),isOn:$record).toggleStyle(.switch).disabled(denied)
                    Text(t(denied ? "accessDenied" : (record ? "recordSummary" : "manualSummary")))
                        .font(.callout).foregroundStyle(.secondary).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
                }.padding(18).frame(maxWidth:.infinity,alignment:.leading)
                 .background(Color(nsColor:.textBackgroundColor),in:RoundedRectangle(cornerRadius:14))
            }
            if !model.message.isEmpty { Text(model.message).font(.caption).foregroundStyle(.red) }
            HStack {
                Text(t("accessScope")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                Spacer()
                Button(t(trusted ? "finishSetup" : "skipDirect")) {
                    let allowed = AXIsProcessTrusted()
                    if allowed != trusted || (record && PasteAccess.denied(model.monitor.board)) { refresh(); return }
                    model.completeIntroduction(record:record,direct:allowed)
                }.controlSize(.large).buttonStyle(.borderedProminent).disabled(model.changing)
            }
        }
        .padding(24)
        .onAppear(perform:refresh)
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .onReceive(Timer.publish(every:1,on:.main,in:.common).autoconnect()) { _ in
            if requested || trusted { refresh() }
        }
    }
}
