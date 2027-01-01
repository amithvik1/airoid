// The phone's text messages, and whichever chat add-ons are switched on next to them.
import AiroidCore
import SwiftUI

struct MessagesView: View {
    let model: Model
    @State private var openID: String?
    @State private var search = ""
    @State private var draft = ""
    @AppStorage("messagesTab") private var tab = "sms"
    @AppStorage(Addon.google.key) private var google = false
    @AppStorage(Addon.whatsapp.key) private var whatsapp = false

    var body: some View {
        let added = ChatSite.allCases.filter { $0 == .google ? google : whatsapp }
        VStack(spacing: 0) {
            if !added.isEmpty {
                Segments(label: "Messages from", options: [("sms", "SMS")] + added.map { ($0.rawValue, $0.title) },
                         selection: $tab)
                    .padding(.top, 14)
            }
            if let site = added.first(where: { $0.rawValue == tab }) {
                WebChat(site: site).id(site).padding(.top, 10)
            } else {
                texts
            }
        }
    }

    private var texts: some View {
        Group {
            if let conversation = model.state.conversations.first(where: { $0.id == openID }) {
                thread(conversation)
            } else {
                list
            }
        }
        .onAppear { model.loadMessages() }
        .onChange(of: model.state.connected) { model.loadMessages() }
    }

    private var list: some View {
        let shown = model.state.conversations.filter { conversation in
            search.isEmpty || [conversation.name, conversation.number].contains { $0.localizedStandardContains(search) }
                || conversation.messages.contains { $0.body.localizedStandardContains(search) }
        }
        return Page("Messages") { SearchField(text: $search, prompt: "Search messages") } content: {
            Rows(empty: shown.isEmpty ? empty : nil) {
                ForEach(shown) { row($0) }
            }
        }
    }

    private var empty: String {
        if !search.isEmpty { return "No match." }
        if !model.state.connected { return "They appear once your phone is connected." }
        if model.state.textsAllowed == false { return "On your phone, open Airoid\u{2019}s menu and turn on Text messages." }
        return model.state.textsAllowed == nil ? "Asking your phone\u{2026}" : "No text messages."
    }

    private func row(_ conversation: Server.Conversation) -> some View {
        let last = conversation.messages[conversation.messages.count - 1]
        return Button { openID = conversation.id } label: {
            HStack(spacing: 12) {
                Avatar(name: conversation.name, size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title(conversation)).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Text((last.sent ? "You: " : "") + last.body.replacing("\n", with: " "))
                        .font(.system(size: 11)).foregroundStyle(Color.muted).lineLimit(1)
                }
                Spacer()
                Text(when(last.time)).font(.system(size: 11)).foregroundStyle(Color.muted)
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }

    private func thread(_ conversation: Server.Conversation) -> some View {
        Page(title(conversation)) {
            Button("All messages") { openID = nil }.buttonStyle(PillStyle())
        } content: {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(Array(conversation.messages.enumerated()), id: \.offset) { bubble($0.element) }
                }
                .padding(.horizontal, 24).padding(.bottom, 20)
            }
            .defaultScrollAnchor(.bottom)
            .scrollIndicators(.never)
            composer(conversation)
        }
        .onChange(of: conversation.id) { draft = "" }
    }

    @ViewBuilder private func composer(_ conversation: Server.Conversation) -> some View {
        if conversation.number.contains(where: \.isLetter) {
            // A sender such as a bank's name, not a number.
            Text("You cannot reply to \u{201C}\(conversation.number)\u{201D}: it is a name, not a phone number.")
                .font(.system(size: 11)).foregroundStyle(Color.muted).padding(.bottom, 12)
        } else if model.state.canText {
            HStack(spacing: 8) {
                TextField("Text message", text: $draft, axis: .vertical).textFieldStyle(.plain).lineLimit(1...4)
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(Color.surface, in: RoundedRectangle(cornerRadius: 10))
                    .onSubmit { send(conversation) }
                Button("Send") { send(conversation) }.buttonStyle(PillStyle(go: true))
                    .disabled(!canSend)
            }
            .padding(.horizontal, 24).padding(.bottom, 12)
        } else {
            Text("To reply, turn on \u{201C}Send texts from your Mac\u{201D} in Airoid on your phone.")
                .font(.system(size: 11)).foregroundStyle(Color.muted).padding(.bottom, 12)
        }
    }

    private var canSend: Bool {
        model.state.connected && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && draft.utf16.count <= 1000
    }

    private func send(_ conversation: Server.Conversation) {
        guard canSend else { return }
        model.sendText(draft, to: conversation.number)
        draft = ""  // it shows in the thread once the phone has it; a failure comes back as a notification
    }

    private func bubble(_ sms: Server.Sms) -> some View {
        VStack(alignment: sms.sent ? .trailing : .leading, spacing: 2) {
            Text(sms.body).font(.system(size: 13)).textSelection(.enabled)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(sms.sent ? Color.raised : Color.surface, in: RoundedRectangle(cornerRadius: 10))
            Text(when(sms.time)).font(.system(size: 10)).foregroundStyle(Color.muted)
        }
        .frame(maxWidth: .infinity, alignment: sms.sent ? .trailing : .leading)
        .padding(sms.sent ? .leading : .trailing, 48)
    }

    private func title(_ conversation: Server.Conversation) -> String {
        conversation.name.isEmpty ? conversation.number : conversation.name
    }

    private func when(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(date: .abbreviated, time: .omitted)
    }
}
