// What drops from the menu bar: the phone, what can be done with it, and what it last sent.
import AiroidCore
import SwiftUI

struct MenuPanel: View {
    let model: Model
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Addon.media.key) private var media = false
    @AppStorage(Addon.clipboardHistory.key) private var history = false

    var body: some View {
        VStack(spacing: 6) {
            header
            if model.state.connected {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                    tile(model.state.ringing ? "bell.slash.fill" : "bell.and.waves.left.and.right.fill",
                         model.state.ringing ? "Stop" : "Ring", .red) { model.ringPhone() }
                    tile("rectangle.on.rectangle", "Screen", .blue) { model.mirror() }
                    tile("cursorarrow.rays", "Control", .indigo) { model.mirrorAdvanced() }
                    tile("message.fill", "Messages", .green) { show(.messages) }
                    tile("folder.fill", "Send files", .orange) { model.chooseFiles() }
                    tile("doc.on.clipboard.fill", "Clipboard", .teal) { model.copyToPhone() }
                        .help("Send what you copied to the phone")
                    tile(model.paused ? "bell.slash.fill" : "moon.fill", model.paused ? "Resume" : "Pause", .purple) {
                        model.pause(for: model.paused ? nil : .zero)
                    }
                    .help("Pause notifications; right-click for one hour").contextMenu { PauseMenu(model: model) }
                    tile("macwindow", "Open app", .pink) { show(.home) }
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
        .padding(8)
        .frame(width: 272)
        .foregroundStyle(Color.ink)
        .background(RoundedWindow())
        .task(id: model.state.connected) { if model.state.connected { model.loadApps() } }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "iphone").font(.system(size: 18)).foregroundStyle(Color.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.state.connected ? model.state.title : "Airoid").font(.system(size: 13, weight: .semibold))
                Text(status).font(.system(size: 11)).foregroundStyle(Color.muted)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            CircleButton(symbol: "gearshape.fill", label: "Settings", size: 24) { show(.settings) }
            CircleButton(symbol: "power", label: "Quit Airoid", size: 24) { NSApplication.shared.terminate(nil) }
        }
        .widget()
    }

    private var status: String {
        if !model.state.connected { return "Not connected" }
        guard let battery = model.state.battery else { return "Connected" }
        return "Connected \u{00B7} \(battery)%" + (model.state.charging ? " \u{26A1}\u{FE0E}" : "")
    }

    /// A small square that does one thing.
    private func tile(_ symbol: String, _ title: String, _ colour: Color, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(colour).frame(height: 17)
                Text(title).font(.system(size: 9.5)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 48, maxHeight: 48)
            .background(Color.ink.opacity(0.07), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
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
                heading("Apps", "square.grid.2x2.fill", .blue, .apps)
                HStack(alignment: .top, spacing: 4) {
                    ForEach(Array(shown)) { app in
                        Button { model.open(app) } label: {
                            VStack(spacing: 3) {
                                if let icon = app.icon, let image = NSImage(data: icon) {
                                    Image(nsImage: image).resizable().frame(width: 28, height: 28)
                                } else {
                                    Image(systemName: "app.fill").font(.system(size: 24)).frame(width: 28, height: 28)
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
            heading("Clipboard", "doc.on.clipboard.fill", .teal, .clipboard)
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
            heading("Notifications", "bell.fill", .red, .home)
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
                Image(systemName: symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(colour)
                Text(title).font(.system(size: 11, weight: .semibold))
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

/// macOS draws the panel's window with tight corners and offers no setting for them.
private struct RoundedWindow: NSViewRepresentable {
    final class Corners: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, let frame = window.contentView?.superview else { return }
            window.isOpaque = false
            window.backgroundColor = .clear
            frame.wantsLayer = true
            frame.layer?.cornerRadius = 22
            frame.layer?.cornerCurve = .continuous
            frame.layer?.masksToBounds = true
            window.invalidateShadow()
        }
    }

    func makeNSView(context: Context) -> Corners { Corners() }
    func updateNSView(_ nsView: Corners, context: Context) {}
}

private extension View {
    func widget() -> some View {
        padding(8).frame(maxWidth: .infinity)
            .background(Color.ink.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
