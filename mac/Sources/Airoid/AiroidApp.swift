import AiroidCore
import AVFoundation
import CoreImage.CIFilterBuiltins
import SwiftUI
import UserNotifications

@MainActor @Observable
final class Model {
    var state = Server.State()
    private var server: Server?
    private let popup = CallPopup()
    private var audio: CallAudio?
    private let banners = Banners()
    var audioProblem: String?
    var section = Section.keypad
    var muted = false { didSet { audio?.setMuted(muted) } }

    init() {
        AVCaptureDevice.requestAccess(for: .audio) { _ in }  // ask now, not during a call
        UNUserNotificationCenter.current().delegate = banners
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }
        do {
            let server = try Server(folder: URL.applicationSupportDirectory.appending(path: "Airoid"), onClipboard: { text in
                Task { @MainActor in
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
            }, onNotification: { app, title, text in
                Banners.show(app: app, title: title, text: text)
            }) { [weak self] state in
                Task { @MainActor in
                    guard let self else { return }
                    self.state = state
                    self.followCall()
                    self.popup.update(self)
                }
            }
            try server.start(port: 47653)
            self.server = server
        } catch {
            state.error = error.localizedDescription
        }
    }

    func pairNewPhone() { server?.pairNewPhone() }
    func dial(_ number: String, name: String = "") { server?.dial(number, name: name) }
    func loadContacts() { server?.requestContacts() }
    func clearRecents() { server?.clearRecents() }
    func send(_ files: [URL]) { server?.send(files: files) }
    func clearTransfers() { server?.clearTransfers() }
    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        NSApplication.shared.activate()
        if panel.runModal() == .OK { send(panel.urls) }
    }
    func tone(_ digit: String) { server?.tone(digit) }
    var canCall: Bool { state.connected && state.call == nil }
    /// Sound is on the Mac exactly while a call answered here is running.
    private func followCall() {
        if state.call?.answered == nil {
            audio?.stop()
            audio = nil
            audioProblem = nil
            muted = false
        } else if audio == nil {
            let server = server
            let audio = CallAudio(model: state.phoneName, onLive: { server?.mutePhone($0) }) { [weak self] problem in
                Task { @MainActor in self?.audioProblem = problem }
            }
            audio.start()
            self.audio = audio
        }
    }

    func search() { server?.search() }
    func answer() { server?.answer() }
    func end() { server?.end() }
}

/// The phone's notifications, shown as the Mac's own. macOS settings decide how, or whether at all.
private final class Banners: NSObject, UNUserNotificationCenterDelegate {
    static func show(app: String, title: String, text: String) {
        let content = UNMutableNotificationContent()
        content.title = title.isEmpty ? app : title
        content.subtitle = title.isEmpty ? "" : app
        content.body = text
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    // Also while Airoid is the app in front.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner, .list] }
}

@main
struct AiroidApp: App {
    @State private var model = Model()

    var body: some Scene {
        MenuBarExtra("Airoid", systemImage: "waveform") {
            Text(model.state.connected ? "\(model.state.phoneName), connected" : "Not connected")
            Divider()
            OpenWindowButton(title: "Open Airoid") {}
            OpenWindowButton(title: "Settings…") { model.section = .settings }
            if model.state.connected {
                Button("Send Files…") { model.chooseFiles() }
            }
            if !model.state.connected { Button("Search for Phone") { model.search() } }
            Button("Quit") { NSApplication.shared.terminate(nil) }
        }
        Window("Airoid", id: "main") {
            MainView(model: model)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 720, height: 660)
        .windowResizability(.contentMinSize)
        .defaultLaunchBehavior(.presented)
    }
}

private struct OpenWindowButton: View {
    let title: String
    let first: () -> Void
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button(title) {
            first()
            openWindow(id: "main")
            NSApplication.shared.activate()
        }
    }
}
