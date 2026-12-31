// The screens of docs/design/ui.html.
import CoreImage.CIFilterBuiltins
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
    static let surface = Color(hex: 0x131416), line = Color(hex: 0x282B2F), muted = Color(hex: 0x8B9299)
    static let teal = Color(hex: 0x3BE3DB), signalBlue = Color(hex: 0x14AAFF)
}

/// Flat while there is no phone, raised while connected.
struct Wave: View {
    let on: Bool

    var body: some View {
        HStack(spacing: 5) {
            ForEach(Array([14.0, 28, 44, 28, 14].enumerated()), id: \.offset) { _, height in
                Capsule().frame(width: 5, height: on ? height : 5)
            }
        }
        .foregroundStyle(on ? AnyShapeStyle(LinearGradient(colors: [.teal, .signalBlue], startPoint: .topLeading, endPoint: .bottomTrailing))
                            : AnyShapeStyle(Color.line))
        .frame(height: 44)
        .accessibilityHidden(true)
    }
}

struct MainView: View {
    let model: Model

    var body: some View {
        VStack(spacing: 16) {
            if let code = model.state.pairingCode {
                Wave(on: false)
                Image(nsImage: qrCode(code)).interpolation(.none).resizable()
                    .frame(width: 200, height: 200).padding(14)
                    .background(.white, in: RoundedRectangle(cornerRadius: 14))
                    .accessibilityLabel("Pairing QR code")
                Text("Open Airoid on your phone and scan this code.")
                Text("Both need to be on the same Wi-Fi.").foregroundStyle(Color.muted)
                Button("Phone can't connect? Allow Local Network") { openLocalNetworkSettings() }
                    .buttonStyle(.link).font(.callout)
            } else {
                Spacer()
                Wave(on: model.state.connected)
                Text(model.state.connected ? model.state.phoneName : "Waiting for your phone")
                    .font(.system(size: 20, weight: .semibold))
                Text(model.state.connected ? "Connected" : "It connects when a call comes in, or while Airoid is open on it.")
                    .foregroundStyle(Color.muted)
                Spacer()
                // macOS blocks the app's announcement without saying so.
                if !model.state.connected {
                    Button("Search again") { model.search() }
                    Text("Never connects? Allow Airoid under Local Network.")
                        .font(.callout).foregroundStyle(Color.muted)
                    Button("Open privacy settings") { openLocalNetworkSettings() }
                }
                Button("Pair a different phone") { model.pairNewPhone() }
                    .buttonStyle(.plain).foregroundStyle(Color.muted)
            }
            if let error = model.state.error { Text(error).foregroundStyle(.red) }
        }
        .multilineTextAlignment(.center)
        .padding(32)
        .frame(width: 340, height: 440)
        .background(Color.surface)
        .preferredColorScheme(.dark)
    }

    private func openLocalNetworkSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")!)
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
