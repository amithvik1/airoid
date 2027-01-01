// What the window opens on: what the phone has to say, and what happened lately. The sidebar does the rest.
import AiroidCore
import SwiftUI

struct HomeView: View {
    let model: Model
    @AppStorage(Addon.media.key) private var media = false

    var body: some View {
        let calls = Array(Server.grouped(model.state.recents).prefix(3))
        Page("Home") {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if media && model.state.connected { MediaPlayer(model: model).padding(.bottom, 12) }
                    HStack {
                        heading("Notifications")
                        Spacer()
                        if model.paused { Text("Paused").font(.system(size: 11)).foregroundStyle(Color.muted) }
                        else if model.followPhoneQuiet && model.state.quiet {
                            Text("Phone is on Do Not Disturb").font(.system(size: 11)).foregroundStyle(Color.muted)
                        }
                        PauseMenu(model: model).menuStyle(.button).buttonStyle(PillStyle()).fixedSize()
                    }
                    panel(empty: model.notes.isEmpty ? "New notifications from your phone appear here." : nil) {
                        ForEach(model.notes) { NoteRow(model: model, note: $0) }
                    }
                    heading("Recent calls").padding(.top, 12)
                    panel(empty: calls.isEmpty ? "No calls yet." : nil) {
                        ForEach(calls, id: \.latest.id) { call($0.latest, count: $0.count) }
                    }
                }
                .padding(.horizontal, 24).padding(.bottom, 20)
            }
            .scrollIndicators(.never)
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.muted)
    }

    private func panel(empty: String?, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let empty {
                Text(empty).font(.system(size: 12)).foregroundStyle(Color.muted).padding(10)
            } else {
                rows()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(4)
        .modifier(Panel())
    }

    private func call(_ recent: Server.Recent, count: Int) -> some View {
        let name = recent.name.isEmpty ? recent.number : recent.name
        return HStack(spacing: 12) {
            Avatar(name: recent.name, size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text((name.isEmpty ? "Unknown caller" : name) + (count > 1 ? " (\(count))" : "")).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    .foregroundStyle(recent.kind == .missed ? Color.danger : Color.ink)
                Text("\(recent.kind.title), \(recent.date.formatted(date: .abbreviated, time: .shortened))")
                    .font(.system(size: 11)).foregroundStyle(Color.muted)
            }
            Spacer()
            CircleButton(symbol: "phone.fill", label: "Call \(name)", fill: .call, ink: .white) {
                model.dial(recent.number, name: recent.name)
            }
            .disabled(!model.canCall || recent.number.isEmpty)
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
    }
}

private struct NoteRow: View {
    let model: Model
    let note: Server.Note
    @State private var replying = false
    @State private var reply = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text([note.title, note.app].filter { !$0.isEmpty }.joined(separator: ", "))
                        .font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Text(note.text).font(.system(size: 12)).foregroundStyle(Color.muted).lineLimit(3).textSelection(.enabled)
                }
                Spacer()
                if !note.key.isEmpty {
                    if note.canReply {
                        CircleButton(symbol: "arrowshape.turn.up.left.fill", label: "Reply") {
                            replying.toggle()
                            typing = replying
                        }
                    }
                    CircleButton(symbol: "xmark", label: "Clear on phone") { model.act(on: note.key, reply: nil) }
                        .disabled(!model.state.connected)
                }
            }
            if replying {
                TextField("Reply", text: $reply).textFieldStyle(.roundedBorder).focused($typing)
                    .onSubmit { if !reply.isEmpty { model.act(on: note.key, reply: reply) } }
            }
        }
        .padding(8)
    }
}

/// What the phone is playing. Asks it every two seconds, and only while this is on screen.
struct MediaPlayer: View {
    let model: Model
    var menu = false  // smaller, rounder and tinted in the menu bar's panel
    @State private var probe = NSView()

    private var side: CGFloat { menu ? 24 : 28 }
    private var art: CGFloat { menu ? 36 : 44 }
    private var corner: CGFloat { menu ? 10 : 6 }

    var body: some View {
        let playing = model.state.media
        return HStack(spacing: 8) {
            if let cover = playing?.art, let image = NSImage(data: cover) {
                Image(nsImage: image).resizable().frame(width: art, height: art).clipShape(RoundedRectangle(cornerRadius: corner))
            } else {
                Image(systemName: "music.note").foregroundStyle(Color.muted).frame(width: art, height: art)
                    .background(Color.raised, in: RoundedRectangle(cornerRadius: corner))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(playing?.title ?? (model.state.mediaDenied ? "Not allowed yet" : "Nothing playing"))
                    .font(.system(size: 13, weight: .medium)).lineLimit(1)
                Text(playing?.artist ?? (model.state.mediaDenied ? "Turn on Notifications in Airoid on the phone." : ""))
                    .font(.system(size: 11)).foregroundStyle(Color.muted).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                CircleButton(symbol: "backward.fill", label: "Previous", size: side) { model.media("previous") }
                CircleButton(symbol: playing?.playing == true ? "pause.fill" : "play.fill",
                             label: playing?.playing == true ? "Pause" : "Play", size: side) { model.media("toggle") }
                CircleButton(symbol: "forward.fill", label: "Next", size: side) { model.media("next") }
            }
            .disabled(playing == nil)
        }
        .padding(10)
        .background(menu ? Color(hex: 0xFF8FC7).opacity(0.18) : .surface, in: RoundedRectangle(cornerRadius: menu ? 18 : 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: menu ? 18 : 10, style: .continuous).strokeBorder(menu ? .clear : Color.line))
        .background(Probe(view: probe))
        .task {
            while !Task.isCancelled {
                // The menu bar's panel keeps its views when shut: ask only while it can be seen.
                if probe.window?.occlusionState.contains(.visible) == true { model.media() }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}

private struct Probe: NSViewRepresentable {
    let view: NSView
    func makeNSView(context: Context) -> NSView { view }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
