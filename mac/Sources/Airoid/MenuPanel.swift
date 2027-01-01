// What drops from the menu bar: the phone, what can be done with it, and what it last sent.
import AiroidCore
import SwiftUI

struct MenuPanel: View {
    let model: Model
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Addon.media.key) private var media = false
    @AppStorage(Addon.clipboardHistory.key) private var history = false

    var body: some View {
        VStack(spacing: 8) {
            header
            if model.state.connected {
                HStack(spacing: 8) {
                    tile(model.state.ringing ? "bell.slash.fill" : "bell.and.waves.left.and.right.fill",
                         model.state.ringing ? "Stop" : "Ring", Tile.coral) { model.ringPhone() }
                    tile("rectangle.on.rectangle", "Screen", Tile.blue) { model.mirror() }
                    tile("message.fill", "Messages", Tile.violet) { show(.messages) }
                    tile("folder.fill", "Send files", Tile.amber) { model.chooseFiles() }
                }
                apps
                if media { MediaPlayer(model: model, menu: true) }
            } else {
                Button("Search for Phone") { model.search() }.buttonStyle(PillStyle(go: true))
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
            }
            if history, !model.clips.isEmpty { clips }
            if !model.notes.isEmpty { notifications }
        }
        .padding(10)
        .frame(width: 300)
        .foregroundStyle(Color.ink)
        .onAppear { if model.state.connected { model.loadApps() } }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "iphone").font(.system(size: 17, weight: .semibold)).foregroundStyle(Tile.ink)
                .frame(width: 36, height: 36)
                .background(Color.accent.gradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(model.state.connected ? model.state.title : "Airoid").font(.system(size: 13, weight: .semibold))
                Text(status).font(.system(size: 11)).foregroundStyle(Color.muted)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            CircleButton(symbol: "gearshape.fill", label: "Settings", size: 26) { show(.settings) }
            Menu {
                Button("Open Airoid") { show(.home) }
                if model.state.connected {
                    Button("Advanced Mirroring") { model.mirrorAdvanced() }
                    Button("Send Clipboard to Phone") { model.copyToPhone() }
                }
                PauseMenu(model: model)
                Divider()
                Button("Quit") { NSApplication.shared.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("More")
        }
        .widget()
    }

    private var status: String {
        if !model.state.connected { return "Not connected" }
        guard let battery = model.state.battery else { return "Connected" }
        return "Connected \u{00B7} \(battery)%" + (model.state.charging ? " \u{26A1}\u{FE0E}" : "")
    }

    /// A square that does one thing.
    private func tile(_ symbol: String, _ title: String, _ colour: Color, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).frame(height: 22)
                Text(title).font(.system(size: 10, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(Tile.ink)
            .frame(maxWidth: .infinity, minHeight: 64, maxHeight: 64)
            .background(colour.gradient, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }

    /// The ones opened last, then the rest by name.
    @ViewBuilder private var apps: some View {
        let recent = model.recentApps.compactMap { id in model.state.apps.first { $0.id == id } }
        let shown = (recent + model.state.apps.filter { !model.recentApps.contains($0.id) }).prefix(5)
        if !shown.isEmpty {
            VStack(spacing: 8) {
                heading("Apps", "square.grid.2x2.fill", Tile.blue, .apps)
                HStack(alignment: .top, spacing: 4) {
                    ForEach(Array(shown)) { app in
                        Button { model.open(app) } label: {
                            VStack(spacing: 3) {
                                if let icon = app.icon, let image = NSImage(data: icon) {
                                    Image(nsImage: image).resizable().frame(width: 32, height: 32)
                                } else {
                                    Image(systemName: "app.fill").font(.system(size: 28)).frame(width: 32, height: 32)
                                }
                                Text(app.name).font(.system(size: 9.5)).foregroundStyle(Color.muted).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity).contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle()).help("Open \(app.name)")
                    }
                }
            }
            .widget()
        }
    }

    private var clips: some View {
        VStack(spacing: 7) {
            heading("Clipboard", "doc.on.clipboard.fill", Tile.amber, .clipboard)
            ForEach(Array(model.clips.prefix(2)), id: \.self) { clip in
                row(clip.text, help: "Copy") {
                    Text(clip.text.split(whereSeparator: \.isNewline).joined(separator: " "))
                        .font(.system(size: 11)).lineLimit(1)
                }
            }
        }
        .widget()
    }

    private var notifications: some View {
        VStack(spacing: 7) {
            heading("Notifications", "bell.fill", Tile.coral, .home)
            ForEach(model.notes.prefix(2)) { note in
                row(note.text, help: "Copy the text") {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(note.title.isEmpty ? note.app : note.title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                        Text(note.text).font(.system(size: 11)).foregroundStyle(Color.muted).lineLimit(1)
                    }
                }
            }
        }
        .widget()
    }

    private func row(_ copies: String, help: String, @ViewBuilder label: () -> some View) -> some View {
        Button { model.copy(copies) } label: {
            label().frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 9).padding(.vertical, 6)
                .background(Color.ink.opacity(0.06), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle()).help(help)
    }

    private func heading(_ title: String, _ symbol: String, _ colour: Color, _ section: Section) -> some View {
        Button { show(section) } label: {
            HStack(spacing: 7) {
                Image(systemName: symbol).font(.system(size: 9, weight: .bold)).foregroundStyle(Tile.ink)
                    .frame(width: 18, height: 18)
                    .background(colour.gradient, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                Text(title).font(.system(size: 12, weight: .semibold))
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.muted)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }

    private func show(_ section: Section) {
        model.section = section
        openWindow(id: "main")
        NSApplication.shared.activate()
    }
}

/// The panel's own colours: soft, and dark ink reads on all of them in either theme.
private enum Tile {
    static let coral = Color(hex: 0xFF9C8F), blue = Color(hex: 0x8FC1FF), violet = Color(hex: 0xC3ADFF)
    static let amber = Color(hex: 0xFFD077), ink = Color(hex: 0x1D1D1D)
}

private extension View {
    func widget() -> some View {
        padding(10).frame(maxWidth: .infinity)
            .background(Color.ink.opacity(0.07), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
