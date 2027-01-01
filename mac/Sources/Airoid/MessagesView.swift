// The phone's text messages, to read. Replying is not here.
import AiroidCore
import SwiftUI

struct MessagesView: View {
    let model: Model
    @State private var openID: String?
    @State private var search = ""

    var body: some View {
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
        if model.state.textsAllowed == false { return "On your phone, open Airoid\u{2019}s menu and tap Text messages to allow them." }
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
        }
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
