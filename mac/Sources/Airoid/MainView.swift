// The window and settings, built from standard macOS controls so they follow the system's look.
import CoreImage.CIFilterBuiltins
import SwiftUI
import UniformTypeIdentifiers

struct MainView: View {
    let model: Model
    @State private var section: Section? = .keypad

    private enum Section: String, CaseIterable, Identifiable {
        case keypad = "Keypad", contacts = "Contacts"
        var id: Self { self }
        var symbol: String { self == .keypad ? "circle.grid.3x3.fill" : "person.crop.circle" }
    }

    var body: some View {
        Group {
            if let code = model.state.pairingCode {
                pairing(code)
            } else {
                NavigationSplitView {
                    List(Section.allCases, selection: $section) { Label($0.rawValue, systemImage: $0.symbol) }
                        .navigationSplitViewColumnWidth(min: 160, ideal: 180)
                        .safeAreaInset(edge: .bottom) { status }
                } detail: {
                    Group {
                        if section == .contacts { ContactsView(model: model) } else { KeypadView(model: model) }
                    }
                    .navigationTitle((section ?? .keypad).rawValue)
                    .toolbar {
                        SettingsLink { Label("Settings", systemImage: "gearshape") }.help("Settings")
                    }
                    .safeAreaInset(edge: .bottom) { problems }
                }
            }
        }
        .frame(minWidth: 620, minHeight: 540)
    }

    private var status: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle().fill(model.state.connected ? .green : .secondary).frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text(model.state.connected ? model.state.phoneName : "Waiting for your phone").lineLimit(2)
            }
            if !model.state.connected { Button("Search Again") { model.search() }.buttonStyle(.link) }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
    }

    @ViewBuilder private var problems: some View {
        if let problem = model.state.error ?? model.state.dialProblem {
            Label(problem, systemImage: "exclamationmark.triangle.fill")
                .symbolRenderingMode(.multicolor).padding(10)
        }
    }

    private func pairing(_ code: String) -> some View {
        VStack(spacing: 14) {
            Text("Pair Your Phone").font(.largeTitle.bold())
            Text("Open Airoid on your phone and scan this code.\nBoth need to be on the same Wi-Fi.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
            Image(nsImage: qrCode(code)).interpolation(.none).resizable()
                .frame(width: 220, height: 220).padding(14)
                .background(.white, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityLabel("Pairing QR code")
            Button("Phone Can’t Connect? Allow Local Network…") { openLocalNetworkSettings() }.buttonStyle(.link)
            if let error = model.state.error { Text(error).foregroundStyle(.red) }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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

struct SettingsView: View {
    let model: Model
    @AppStorage(Ringtone.key) private var ringtone = Ringtone.standard
    @State private var preview: NSSound?

    var body: some View {
        Form {
            Section("Calls") {
                Picker("Ringtone", selection: $ringtone) {
                    Text("None").tag("")
                    ForEach(Ringtone.choices(including: ringtone), id: \.self) { Text(Ringtone.name($0)).tag($0) }
                }
                .onChange(of: ringtone) {
                    preview?.stop()
                    preview = Ringtone.sound(ringtone)
                    preview?.play()
                }
                LabeledContent("Your own sound") { Button("Choose File…") { chooseRingtone() } }
            }
            Section("Phone") {
                LabeledContent("Status", value: model.state.connected ? "Connected to \(model.state.phoneName)" : "Not connected")
                LabeledContent("Local Network access") { Button("Open Privacy Settings…") { openLocalNetworkSettings() } }
                LabeledContent("Pairing") { Button("Pair a Different Phone…") { model.pairNewPhone() } }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .onDisappear { preview?.stop() }
    }

    private func chooseRingtone() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        if panel.runModal() == .OK, let url = panel.url { ringtone = url.path }
    }
}

private func openLocalNetworkSettings() {
    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")!)
}
