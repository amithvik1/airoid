import SwiftUI

@main
struct AiroidApp: App {
    var body: some Scene {
        MenuBarExtra("Airoid", systemImage: "phone.connection") {
            OpenWindowButton()
            Button("Quit") { NSApplication.shared.terminate(nil) }
        }
        Window("Airoid", id: "main") {
            Text("Not connected").frame(minWidth: 480, minHeight: 320)
        }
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
