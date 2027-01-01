// The window: a narrow rail and one quiet pane.
import AVFoundation
import AiroidCore
import CoreImage.CIFilterBuiltins
import SwiftUI
import UniformTypeIdentifiers

enum Section: String, CaseIterable {
    case home = "Home", keypad = "Keypad", recents = "Recents", contacts = "Contacts", messages = "Messages", files = "Files", apps = "Apps", photos = "Photos", phoneFiles = "Phone files", clipboard = "Clipboard", camera = "Camera", settings = "Settings"

    var symbol: String {
        switch self {
        case .home: "square.grid.2x2"
        case .keypad: "circle.grid.3x3.fill"
        case .recents: "clock"
        case .contacts: "person.2"
        case .messages: "message"
        case .files: "arrow.up.arrow.down"
        case .apps: "square.grid.3x3"
        case .photos: "photo"
        case .phoneFiles: "folder"
        case .clipboard: "list.clipboard"
        case .camera: "video"
        case .settings: "gearshape"
        }
    }
}

struct MainView: View {
    let model: Model
    @State private var number = ""
    @State private var person: Server.Contact?  // whose card is open over the list
    @State private var dropping = false
    @AppStorage(Addon.photos.key) private var photos = false
    @AppStorage(Addon.phoneFiles.key) private var phoneFiles = false
    @AppStorage(Addon.clipboardHistory.key) private var history = false

    @AppStorage(Addon.camera.key) private var camera = false
    @AppStorage(Addon.earbuds.key) private var earbuds = false
    @AppStorage(Addon.phoneControls.key) private var controls = false

    /// Everything but Settings, which has its own place, and add-ons that are off.
    private var pages: [Section] {
        Section.allCases.filter {
            switch $0 {
            case .settings: false
            case .photos: photos
            case .phoneFiles: phoneFiles
            case .clipboard: history
            case .camera: camera
            default: true
            }
        }
    }

    var body: some View {
        Group {
            if let code = model.state.pairingCode {
                pairing(code)
            } else {
                HStack(spacing: 0) {
                    rail
                    Rectangle().fill(Color.line).frame(width: 1).ignoresSafeArea()
                    pane.frame(maxWidth: .infinity, maxHeight: .infinity)
                        .safeAreaInset(edge: .bottom, spacing: 0) { problems }
                        .background(Color.ground.ignoresSafeArea())
                }
                .overlay {
                    if dropping {
                        RoundedRectangle(cornerRadius: 10).stroke(Color.accent, style: StrokeStyle(lineWidth: 2, dash: [8]))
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
            }
        }
        .frame(minWidth: 640, minHeight: 620)
        .background(Color.ground)
        .foregroundStyle(Color.ink)
        .tint(Color.accent)
        .onAppear { model.loadContacts() }
        .onChange(of: model.section) { person = nil }
    }

    private var rail: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(pages, id: \.self) { item($0) }
            Rectangle().fill(Color.line).frame(height: 1).padding(.vertical, 8)
            Group {
                action("Mirror screen", "rectangle.on.rectangle") { model.mirror() }
                action("Advanced mirroring", "cursorarrow.rays") { model.mirrorAdvanced() }
                action("Send clipboard", "doc.on.clipboard") { model.copyToPhone() }
                action("Send files\u{2026}", "paperplane") { model.chooseFiles() }
                if controls {
                    action(model.state.quiet ? "Do Not Disturb off" : "Do Not Disturb", model.state.quiet ? "moon.fill" : "moon") {
                        model.toggleQuiet()
                    }
                    action("Set wallpaper\u{2026}", "photo.on.rectangle") { model.chooseWallpaper() }
                }
            }
            .disabled(!model.state.connected)
            .opacity(model.state.connected ? 1 : 0.4)
            if earbuds { EarbudsMenu() }
            if let note = model.clipboardNote {
                Text(note).font(.system(size: 11)).foregroundStyle(Color.muted).padding(.horizontal, 8)
            }
            Spacer()
            item(.settings)
            Rectangle().fill(Color.line).frame(height: 1).padding(.vertical, 8)
            device
        }
        .padding(.horizontal, 10).padding(.top, 16).padding(.bottom, 12)
        .frame(width: 190, alignment: .leading)
        .background(SidebarMaterial().ignoresSafeArea())
    }

    /// Which phone, whether it is there, and how much charge it has.
    private var device: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Wave(on: model.state.connected, height: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.state.connected ? model.state.title : "No phone").font(.system(size: 13, weight: .semibold))
                        .lineLimit(2).foregroundStyle(Color.ink)
                    if !model.state.connected {
                        Text("Looking for it")
                    } else if let battery = model.state.battery {
                        let level = [0, 25, 50, 75, 100].min { abs($0 - battery) < abs($1 - battery) }!
                        Label("\(battery)%\(model.state.charging ? ", charging" : "")",
                              systemImage: model.state.charging ? "battery.100percent.bolt" : "battery.\(level)percent")
                            .foregroundStyle(battery <= 15 && !model.state.charging ? Color.danger : Color.muted)
                    } else {
                        Text("Connected")
                    }
                }
                .font(.system(size: 11)).foregroundStyle(Color.muted)
            }
            if !model.state.connected {
                Button("Search again") { model.search() }.buttonStyle(PillStyle())
            }
        }
        .padding(.horizontal, 8)
    }

    private func item(_ section: Section) -> some View {
        let here = model.section == section
        return action(section.rawValue, section.symbol, here: here) { model.section = section }
            .accessibilityAddTraits(here ? .isSelected : [])
    }

    private func action(_ title: String, _ symbol: String, here: Bool = false, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 8) {
                Image(systemName: symbol).frame(width: 18).foregroundStyle(Color.accent)
                Text(title)
            }
            .font(.system(size: 13))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(here ? Color.ink.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }

    @ViewBuilder private var pane: some View {
        if let person {
            PersonView(model: model, person: person) { self.person = nil }
        } else {
            switch model.section {
            case .home: HomeView(model: model)
            case .keypad: KeypadView(model: model, number: $number)
            case .recents: RecentsView(model: model) { person = $0 }
            case .contacts: ContactsView(model: model) { person = $0 }
            case .messages: MessagesView(model: model)
            case .files: FilesView(model: model)
            case .apps: AppsView(model: model)
            case .photos: PhotosView(model: model)
            case .phoneFiles: PhoneFilesView(model: model)
            case .clipboard: ClipboardView(model: model)
            case .camera: CameraView(model: model)
            case .settings: SettingsView(model: model)
            }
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
                .background(.white, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityLabel("Pairing QR code")
            Text("Open Airoid on your phone and scan this code.\nBoth need to be on the same Wi-Fi.")
                .foregroundStyle(Color.muted).multilineTextAlignment(.center)
            Button("Phone can’t connect? Allow Local Network") { openLocalNetworkSettings() }
                .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Color.accent)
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
            ScrollView {
            VStack(spacing: 0) {
                row("Appearance") {
                    Segments(label: "Appearance", options: [("system", "System"), ("light", "Light"), ("dark", "Dark")],
                             selection: Bindable(Look.shared).mode)
                }
                row("Accent colour") { accents }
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
                row("Microphone for calls") { MicrophonePicker() }
                row("Your own sound") { Button("Choose file") { chooseRingtone() } }
                row("Recent calls on this Mac") {
                    Button("Clear") { model.clearRecents() }.disabled(model.state.recents.isEmpty)
                }
                row("Phone notifications") {
                    Button("Open settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
                    }
                }
                row("Quiet while the phone is on Do Not Disturb") {
                    Toggle("Quiet while the phone is on Do Not Disturb", isOn: Bindable(model).followPhoneQuiet)
                        .toggleStyle(.switch).labelsHidden().controlSize(.small)
                }
                row("Local Network access") { Button("Open settings") { openLocalNetworkSettings() } }
                row("Pairing") { Button("Pair a different phone") { model.pairNewPhone() } }
            }
            .buttonStyle(PillStyle())
            .padding(.horizontal, 14)
            .modifier(Panel())
            .padding(.horizontal, 24)
            addons
            }
            .scrollIndicators(.never)
        }
        .onDisappear { preview?.stop() }
    }

    private var addons: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Add-ons").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.muted)
            VStack(spacing: 0) {
                ForEach(Addon.allCases, id: \.self) { addon in
                    AddonRow(addon: addon)
                    if addon != Addon.allCases.last { Rectangle().fill(Color.line).frame(height: 1) }
                }
            }
            .padding(.horizontal, 14)
            .modifier(Panel())
        }
        .padding(.horizontal, 24).padding(.vertical, 16)
    }

    private var accents: some View {
        HStack(spacing: 8) {
            ForEach(Look.presets, id: \.color) { preset in
                let chosen = Look.shared.accent == preset.color
                Button { Look.shared.accent = preset.color } label: {
                    Circle().fill(Color(hex: UInt32(preset.color))).frame(width: 20, height: 20)
                        .overlay(Circle().strokeBorder(Color.ink, lineWidth: chosen ? 2 : 0))
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(preset.name).help(preset.name)
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
            ColorPicker("Your own colour", selection: Binding {
                Color(hex: UInt32(Look.shared.accent))
            } set: { color in
                guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
                Look.shared.accent = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent]
                    .reduce(0) { $0 << 8 | Int(($1 * 255).rounded()) }
            }, supportsOpacity: false)
            .labelsHidden()
        }
    }

    private func row(_ title: String, @ViewBuilder control: () -> some View) -> some View {
        HStack {
            Text(title)
            Spacer()
            control()
        }
        .font(.system(size: 13))
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) { if title != "Pairing" { Rectangle().fill(Color.line).frame(height: 1) } }
    }

    private func chooseRingtone() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        if panel.runModal() == .OK, let url = panel.url { ringtone = url.path }
    }
}

private struct MicrophonePicker: View {
    @AppStorage("microphone") private var chosen = ""  // its unique id; empty follows the Mac

    var body: some View {
        let devices = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone], mediaType: .audio, position: .unspecified).devices
        Picker("Microphone for calls", selection: $chosen) {
            Text("The Mac\u{2019}s default").tag("")
            ForEach(devices, id: \.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
        }
        .labelsHidden().fixedSize()
    }
}

private struct AddonRow: View {
    let addon: Addon
    @AppStorage private var on: Bool

    init(addon: Addon) {
        self.addon = addon
        _on = AppStorage(wrappedValue: false, addon.key)
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(addon.title).font(.system(size: 13))
                Text(addon.detail).font(.system(size: 11)).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Toggle(addon.title, isOn: $on).toggleStyle(.switch).labelsHidden().controlSize(.small)
        }
        .padding(.vertical, 9)
        .onChange(of: on) {
            if !on, let site = ChatSite(rawValue: addon.rawValue) { WebChat.close(site) }
        }
    }
}

/// A title, what belongs next to it, and what is under it.
struct Page<Accessory: View, Content: View>: View {
    let title: String
    private var back: (() -> Void)?  // a page opened from a list: an arrow before its title, and Escape
    @ViewBuilder let accessory: Accessory
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder accessory: () -> Accessory = { EmptyView() }, @ViewBuilder content: () -> Content) {
        self.title = title
        self.accessory = accessory()
        self.content = content()
    }

    // Not an initialiser parameter: there it swallowed the accessory's braces on every page.
    func onBack(_ action: @escaping () -> Void) -> Self {
        var page = self
        page.back = action
        return page
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                if let back {
                    CircleButton(symbol: "chevron.left", label: "Back", action: back).keyboardShortcut(.cancelAction)
                }
                Text(title).font(.system(size: 20, weight: .semibold)).lineLimit(1)
                Spacer()
                accessory
            }
            .frame(height: 28)
            .padding(.horizontal, 24)
            content
        }
        .padding(.top, 14)
        .frame(maxWidth: 640, maxHeight: .infinity, alignment: .top)
    }
}

private func openLocalNetworkSettings() {
    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")!)
}
