import AiroidCore
import CoreImage.CIFilterBuiltins
import SwiftUI

@MainActor @Observable
final class Model {
    var state = Server.State()
    private var server: Server?

    init() {
        do {
            let server = try Server(folder: URL.applicationSupportDirectory.appending(path: "Airoid")) { [weak self] state in
                Task { @MainActor in self?.state = state }
            }
            try server.start()
            self.server = server
        } catch {
            state.error = error.localizedDescription
        }
    }

    func pairNewPhone() { server?.pairNewPhone() }
}

@main
struct AiroidApp: App {
    @State private var model = Model()

    var body: some Scene {
        MenuBarExtra("Airoid", systemImage: "waveform") {
            Text(model.state.connected ? "\(model.state.phoneName), connected" : "Not connected")
            Divider()
            OpenWindowButton()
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
