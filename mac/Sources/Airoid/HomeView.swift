// What the window opens on: what the phone has to say, and what happened lately. The sidebar does the rest.
import AiroidCore
import SwiftUI

struct HomeView: View {
    let model: Model

    var body: some View {
        let calls = Array(model.state.recents.prefix(3))
        Page("Home") {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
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
                        ForEach(calls) { call($0) }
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

    private func call(_ recent: Server.Recent) -> some View {
        let name = recent.name.isEmpty ? recent.number : recent.name
        return HStack(spacing: 12) {
            Avatar(name: recent.name, size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(name.isEmpty ? "Unknown caller" : name).font(.system(size: 13, weight: .medium)).lineLimit(1)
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
