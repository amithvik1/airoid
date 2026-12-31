import AiroidCore
import CoreImage.CIFilterBuiltins
import SwiftUI

@MainActor @Observable
final class Model {
    var state = Server.State()
    private var server: Server?
    private let popup = CallPopup()

    init() {
        do {
            let server = try Server(folder: URL.applicationSupportDirectory.appending(path: "Airoid")) { [weak self] state in
                Task { @MainActor in
                    guard let self else { return }
                    self.state = state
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
    func search() { server?.search() }
    func answer() { server?.answer() }
    func end() { server?.end() }
}

@main
struct AiroidApp: App {
    @State private var model = Model()

    var body: some Scene {
        MenuBarExtra("Airoid", systemImage: "waveform") {
            Text(model.state.connected ? "\(model.state.phoneName), connected" : "Not connected")
            Divider()
            OpenWindowButton()
            if !model.state.connected { Button("Search for Phone") { model.search() } }
            Button("Quit") { NSApplication.shared.terminate(nil) }
        }
        Window("Airoid", id: "main") {
            MainView(model: model)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.presented)
    }
}

private struct OpenWindowButton: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("Open Airoid") {
            openWindow(id: "main")
            NSApplication.shared.activate()
        }
    }
}
