// What drops from the menu bar: the phone, what can be done with it, and what it last sent.
import AiroidCore
import SwiftUI

struct MenuPanel: View {
    let model: Model
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Addon.media.key) private var media = false
    @AppStorage(Addon.clipboardHistory.key) private var history = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if model.state.connected {
                HStack(alignment: .top) {
                    action(model.state.ringing ? "bell.slash.fill" : "bell.and.waves.left.and.right.fill",
                           model.state.ringing ? "Stop" : "Ring Phone", on: model.state.ringing) { model.ringPhone() }
                    action("rectangle.on.rectangle", "Screen") { model.mirror() }
                    action("message.fill", "Messages") { show(.messages) }
                    action("folder.fill", "Send files") { model.chooseFiles() }
                }
                apps
                if media { MediaPlayer(model: model) }
            } else {
                Button("Search for Phone") { model.search() }.buttonStyle(PillStyle(go: true))
            }
            if history, !model.clips.isEmpty { clips }
            if !model.notes.isEmpty { notifications }
        }
        .padding(14)
        .frame(width: 330)
        .foregroundStyle(Color.ink)
        .onAppear { if model.state.connected { model.loadApps() } }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "iphone").font(.system(size: 24)).foregroundStyle(Color.muted)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.state.connected ? model.state.title : "Airoid").font(.system(size: 14, weight: .semibold))
                Text(status).font(.system(size: 11)).foregroundStyle(Color.muted)
            }
            .lineLimit(1)
            Spacer()
            CircleButton(symbol: "gearshape.fill", label: "Settings") { show(.settings) }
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
    }

    private var status: String {
        if !model.state.connected { return "Not connected" }
        guard let battery = model.state.battery else { return "Connected" }
        return "Connected \u{00B7} \(battery)%" + (model.state.charging ? ", charging" : "")
    }

    private func action(_ symbol: String, _ title: String, on: Bool = false, _ run: @escaping () -> Void) -> some View {
        VStack(spacing: 5) {
            CircleButton(symbol: symbol, label: title, size: 44, fill: on ? .accent : .ink.opacity(0.1),
                         ink: on ? .onAccent : .ink, action: run)
            Text(title).font(.system(size: 11)).foregroundStyle(Color.muted).accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity)
    }

    /// The ones opened last, then the rest by name.
    @ViewBuilder private var apps: some View {
        let recent = model.recentApps.compactMap { id in model.state.apps.first { $0.id == id } }
        let shown = (recent + model.state.apps.filter { !model.recentApps.contains($0.id) }).prefix(5)
        if !shown.isEmpty {
            heading("Apps", .apps)
            HStack(alignment: .top, spacing: 4) {
                ForEach(Array(shown)) { app in
                    Button { model.open(app) } label: {
                        VStack(spacing: 4) {
                            if let icon = app.icon, let image = NSImage(data: icon) {
                                Image(nsImage: image).resizable().frame(width: 36, height: 36)
                            } else {
                                Image(systemName: "app.fill").font(.system(size: 30)).frame(width: 36, height: 36)
                            }
                            Text(app.name).font(.system(size: 10)).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity).contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle()).help("Open \(app.name)")
                }
            }
        }
    }

    @ViewBuilder private var clips: some View {
        heading("Clipboard", .clipboard)
        card {
            ForEach(Array(model.clips.prefix(3)), id: \.self) { clip in
                Button { model.copy(clip.text) } label: {
                    Text(clip.text.split(whereSeparator: \.isNewline).joined(separator: " "))
                        .font(.system(size: 12)).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(PressStyle()).help("Copy")
            }
        }
    }

    @ViewBuilder private var notifications: some View {
        heading("Notifications", .home)
        ForEach(model.notes.prefix(3)) { note in
            Button { model.copy(note.text) } label: {
                card {
                    Text(note.title.isEmpty ? note.app : note.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Text(note.text).font(.system(size: 11)).foregroundStyle(Color.muted).lineLimit(2)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle()).help("Copy the text")
        }
    }

    private func heading(_ title: String, _ section: Section) -> some View {
        Button { show(section) } label: {
            HStack {
                Text(title).font(.system(size: 13, weight: .semibold))
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.muted)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle()).padding(.top, 2)
    }

    private func card(@ViewBuilder _ rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 5, content: rows)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(Color.ink.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
    }

    private func show(_ section: Section) {
        model.section = section
        openWindow(id: "main")
        NSApplication.shared.activate()
    }
}
