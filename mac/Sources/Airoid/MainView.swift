// The window: a narrow rail and one quiet pane.
import AiroidCore
import CoreImage.CIFilterBuiltins
import SwiftUI
import UniformTypeIdentifiers

enum Section: String, CaseIterable {
    case keypad = "Keypad", recents = "Recents", contacts = "Contacts", files = "Files", settings = "Settings"

    var symbol: String {
        switch self {
        case .keypad: "circle.grid.3x3.fill"
        case .recents: "clock"
        case .contacts: "person.2"
        case .files: "arrow.up.arrow.down"
        case .settings: "gearshape"
        }
    }
}

struct MainView: View {
    let model: Model
    @State private var number = ""
    @State private var person: Server.Contact?  // whose card is open over the list
    @State private var dropping = false
    @Namespace private var highlight
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        ZStack {
            if let code = model.state.pairingCode {
                pairing(code).transition(.fadeThrough())
            } else {
                HStack(spacing: 0) {
                    rail
                    Rectangle().fill(Color.line).frame(width: 1)
                    ZStack { pane }.frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
                        .animation(.smooth(duration: 0.3), value: model.section)
                        .animation(.smooth(duration: 0.3), value: person == nil)
                        .safeAreaInset(edge: .bottom, spacing: 0) { problems }
                }
                .overlay {
                    if dropping {
                        RoundedRectangle(cornerRadius: 16).stroke(.signal, style: StrokeStyle(lineWidth: 2, dash: [8]))
                            .padding(10).allowsHitTesting(false)
                    }
                }
                .dropDestination(for: URL.self) { urls, _ in
                    let files = urls.filter(\.isFileURL)
                    guard model.state.connected, !files.isEmpty else { return false }
                    model.send(files)
                    model.section = .files
                    return true
                } isTargeted: { dropping = $0 && model.state.connected }
                .animation(.easeOut(duration: 0.15), value: dropping)
                .transition(.fadeThrough())
            }
        }
        .animation(.smooth(duration: 0.35), value: model.state.pairingCode == nil)
        .frame(minWidth: 640, minHeight: 620)
        .background(Color.ground)
        .foregroundStyle(Color.ink)
        .tint(.teal)
        .preferredColorScheme(.dark)
        .onAppear { model.loadContacts() }
        .onChange(of: model.section) { person = nil }
    }

    private var rail: some View {
        VStack(alignment: .leading, spacing: 4) {
            Wave(on: model.state.connected, height: 30)
            Text(model.state.connected ? model.state.phoneName : "No phone").font(.system(size: 15, weight: .semibold))
                .lineLimit(1).padding(.top, 8)
            Text(model.state.connected ? "Connected" : "Looking for it").font(.system(size: 12)).foregroundStyle(Color.muted)
            if !model.state.connected {
                Button("Search again") { model.search() }.buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Color.teal)
            }
            Spacer().frame(height: 24)
            ForEach(Section.allCases.dropLast(), id: \.self) { item($0) }
            Spacer()
            item(.settings)
        }
        .padding(.horizontal, 12).padding(.top, 20).padding(.bottom, 14)
        .frame(width: 176, alignment: .leading)
    }

    private func item(_ section: Section) -> some View {
        let here = model.section == section
        return Button { model.section = section } label: {
            Label { Text(section.rawValue) } icon: { Image(systemName: section.symbol).frame(width: 18) }
                .font(.system(size: 13, weight: here ? .semibold : .regular))
                .foregroundStyle(here ? Color.teal : Color.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background {
                    // One highlight that slides between the items.
                    if here {
                        RoundedRectangle(cornerRadius: 9).fill(Color.teal.opacity(0.1))
                            .matchedGeometryEffect(id: "here", in: highlight)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .animation(still ? nil : .snappy(duration: 0.3), value: model.section)
        .accessibilityAddTraits(here ? .isSelected : [])
    }

    @ViewBuilder private var pane: some View {
        if let person {
            PersonView(model: model, person: person) { self.person = nil }
                .transition(.slide(x: still ? 0 : 48))
        } else {
            Group { switch model.section {
            case .keypad: KeypadView(model: model, number: $number)
            case .recents: RecentsView(model: model) { person = $0 }
            case .contacts: ContactsView(model: model) { person = $0 }
            case .files: FilesView(model: model)
            case .settings: SettingsView(model: model)
            } }
            .id(model.section)
            .transition(.fadeThrough(y: still ? 0 : 14))
        }
    }

    @ViewBuilder private var problems: some View {
        if let problem = model.state.error ?? model.state.dialProblem {
            Label(problem, systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 12)).foregroundStyle(Color.danger).padding(12)
        }
    }

    private func pairing(_ code: String) -> some View {
        VStack(spacing: 16) {
            Wave(on: false)
            Text("Pair your phone").font(.system(size: 24, weight: .semibold))
            Image(nsImage: qrCode(code)).interpolation(.none).resizable()
                .frame(width: 220, height: 220).padding(14)
                .background(.white, in: RoundedRectangle(cornerRadius: 14))
                .accessibilityLabel("Pairing QR code")
            Text("Open Airoid on your phone and scan this code.\nBoth need to be on the same Wi-Fi.")
                .foregroundStyle(Color.muted).multilineTextAlignment(.center)
            Button("Phone can’t connect? Allow Local Network") { openLocalNetworkSettings() }
                .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Color.teal)
            if let error = model.state.error { Text(error).foregroundStyle(Color.danger) }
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
        Page("Settings") {
            VStack(spacing: 0) {
                row("Ringtone") {
                    Menu(ringtone.isEmpty ? "None" : Ringtone.name(ringtone)) {
                        Picker("Ringtone", selection: $ringtone) {
                            Text("None").tag("")
                            ForEach(Ringtone.choices(including: ringtone), id: \.self) { Text(Ringtone.name($0)).tag($0) }
                        }
                        .pickerStyle(.inline).labelsHidden()
                    }
                    .menuStyle(.button).fixedSize()
                    .onChange(of: ringtone) {
                        preview?.stop()
                        preview = Ringtone.sound(ringtone)
                        preview?.play()
                    }
                }
                row("Your own sound") { Button("Choose file") { chooseRingtone() } }
                row("Recent calls on this Mac") {
                    Button("Clear") { model.clearRecents() }.disabled(model.state.recents.isEmpty)
                }
                row("Local Network access") { Button("Open settings") { openLocalNetworkSettings() } }
                row("Pairing") { Button("Pair a different phone") { model.pairNewPhone() } }
            }
            .buttonStyle(PillStyle())
            .padding(.horizontal, 24)
            Spacer()
        }
        .onDisappear { preview?.stop() }
    }

    private func row(_ title: String, @ViewBuilder control: () -> some View) -> some View {
        HStack {
            Text(title)
            Spacer()
            control()
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.line).frame(height: 1) }
    }

    private func chooseRingtone() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        if panel.runModal() == .OK, let url = panel.url { ringtone = url.path }
    }
}

/// A title and what is under it.
struct Page<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.system(size: 24, weight: .semibold)).padding(.horizontal, 24)
            content
        }
        .padding(.top, 20)
        .frame(maxWidth: 560, maxHeight: .infinity, alignment: .top)
    }
}

private func openLocalNetworkSettings() {
    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")!)
}
