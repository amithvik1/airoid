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
        MenuBarExtra("Airoid", systemImage: "phone.connection") {
            Text(model.state.connected ? "Connected" : "Not connected")
            OpenWindowButton()
            Button("Quit") { NSApplication.shared.terminate(nil) }
        }
        Window("Airoid", id: "main") {
            MainView(model: model).frame(minWidth: 480, minHeight: 420)
        }
    }
}

private struct MainView: View {
    let model: Model

    var body: some View {
        VStack(spacing: 16) {
            if let error = model.state.error { Text(error).foregroundStyle(.red) }
            if model.state.connected {
                Text("Connected").font(.title)
            } else if let code = model.state.pairingCode {
                Text("Scan this with Airoid on your phone")
                Image(nsImage: qrCode(code)).interpolation(.none).resizable()
                    .frame(width: 280, height: 280).accessibilityLabel("Pairing QR code")
            } else {
                Text("Waiting for your phone…").font(.title2)
            }
            if model.state.pairingCode == nil {
                Button("Pair a different phone") { model.pairNewPhone() }
            }
        }
        .padding()
    }

    private func qrCode(_ text: String) -> NSImage {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        guard let image = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)) else { return NSImage() }
        let representation = NSCIImageRep(ciImage: image)
        let result = NSImage(size: representation.size)
        result.addRepresentation(representation)
        return result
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
