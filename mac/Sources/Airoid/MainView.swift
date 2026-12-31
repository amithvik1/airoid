// The window and settings, built from standard macOS controls so they follow the system's look.
import AiroidCore
import CoreImage.CIFilterBuiltins
import SwiftUI
import UniformTypeIdentifiers

struct MainView: View {
    let model: Model
    @State private var pick: Pick?
    @State private var number = ""

    var body: some View {
        Group {
            if let code = model.state.pairingCode {
                pairing(code)
            } else {
                NavigationSplitView {
                    Sidebar(model: model, pick: $pick)
                        .navigationSplitViewColumnWidth(min: 230, ideal: 260, max: 340)
                } detail: {
                    Group {
                        if let person { PersonView(model: model, person: person) } else { KeypadView(model: model, number: $number) }
                    }
                    .navigationTitle(person == nil ? "Keypad" : "")
                    .toolbar {
                        Button { pick = nil } label: { Label("Keypad", systemImage: "circle.grid.3x3.fill") }
                            .disabled(person == nil).help("Keypad")
                        SettingsLink { Label("Settings", systemImage: "gearshape") }.help("Settings")
                    }
                    .safeAreaInset(edge: .bottom) { problems }
                }
            }
        }
        .frame(minWidth: 640, minHeight: 600)
        .onAppear { model.loadContacts() }
    }

    private var person: Server.Contact? {
        switch pick {
        case .person(let person): return person
        case .recent(let id):
            guard let recent = model.state.recents.first(where: { $0.id == id }) else { return nil }
            let key = Server.numberKey(recent.number)
            return model.state.contacts.first { $0.numbers.contains { Server.numberKey($0) == key } }
                ?? Server.Contact(name: recent.name.isEmpty ? recent.number : recent.name, numbers: [recent.number])
        case nil: return nil
        }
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
                LabeledContent("Recent calls on this Mac") {
                    Button("Clear") { model.clearRecents() }.disabled(model.state.recents.isEmpty)
                }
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
