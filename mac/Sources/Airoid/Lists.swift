// Recents and Contacts.
import AiroidCore
import SwiftUI

struct RecentsView: View {
    let model: Model
    let open: (Server.Contact) -> Void
    @State private var search = ""

    var body: some View {
        let shown = model.state.recents.filter { matches(search, $0.name, [$0.number]) }
        Page("Recents") { SearchField(text: $search) } content: {
            Rows(empty: shown.isEmpty ? (search.isEmpty ? "Calls show up here while your phone is connected." : "No match.") : nil) {
                ForEach(Server.grouped(shown), id: \.latest.id) { recent, count in
                    let name = recent.name.isEmpty ? recent.number : recent.name
                    PersonRow(model: model, name: name, number: recent.number, missed: recent.kind == .missed, count: count) {
                        Label("\(recent.kind.title), \(when(recent.date))", systemImage: recent.kind.symbol)
                    } open: {
                        let key = Server.numberKey(recent.number)
                        open(model.state.contacts.first { $0.numbers.contains { Server.numberKey($0) == key } }
                             ?? Server.Contact(name: name, numbers: [recent.number]))
                    }
                }
            }
        }
    }

    private func when(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(date: .abbreviated, time: .omitted)
    }
}

struct ContactsView: View {
    let model: Model
    let open: (Server.Contact) -> Void
    @State private var search = ""

    var body: some View {
        let shown = model.state.contacts.filter { matches(search, $0.name, $0.numbers) }
        Page("Contacts") { SearchField(text: $search) } content: {
            Rows(empty: shown.isEmpty ? (search.isEmpty ? "They appear once your phone is connected." : "No match.") : nil) {
                ForEach(shown, id: \.self) { person in
                    PersonRow(model: model, name: person.name, number: person.numbers.first ?? "", missed: false) {
                        Text(person.numbers.count == 1 ? person.numbers[0] : "\(person.numbers.count) numbers")
                    } open: { open(person) }
                }
            }
        }
    }
}

private func matches(_ search: String, _ name: String, _ numbers: [String]) -> Bool {
    if search.isEmpty { return true }
    let digits = search.filter(\.isNumber)
    return name.localizedStandardContains(search)
        || (!digits.isEmpty && numbers.contains { $0.filter(\.isNumber).contains(digits) })
}

struct SearchField: View {
    @Binding var text: String
    var prompt = "Name or number"

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.muted)
            TextField(prompt, text: $text).textFieldStyle(.plain)
        }
        .font(.system(size: 13))
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.line))
        .frame(width: 200)
    }
}

/// A scrolling panel of rows, or a line saying why there are none.
struct Rows<Content: View>: View {
    let empty: String?
    @ViewBuilder let content: Content

    var body: some View {
        if let empty {
            Text(empty).foregroundStyle(Color.muted).multilineTextAlignment(.center)
                .padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) { content }.padding(4).modifier(Panel())
                    .padding(.horizontal, 24).padding(.bottom, 20)
            }
            .scrollIndicators(.never)
        }
    }
}

private struct PersonRow<Detail: View>: View {
    let model: Model
    let name: String
    let number: String
    let missed: Bool
    var count = 1  // calls this row stands for
    @ViewBuilder let detail: Detail
    let open: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 12) {
            Button(action: open) {
                HStack(spacing: 12) {
                    Avatar(name: name, size: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text((name.isEmpty ? "Unknown caller" : name) + (count > 1 ? " (\(count))" : "")).font(.system(size: 13, weight: .medium)).lineLimit(1)
                            .foregroundStyle(missed ? Color.danger : Color.ink)
                        detail.font(.system(size: 11)).foregroundStyle(Color.muted).lineLimit(1)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            // Shown on hover to keep the list quiet; still there for VoiceOver.
            CircleButton(symbol: "phone.fill", label: "Call \(name)", fill: .call, ink: .white) { model.dial(number, name: name) }
                .disabled(!model.canCall || number.isEmpty)
                .opacity(hover ? 1 : 0.001)
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(hover ? Color.ink.opacity(0.06) : .clear, in: RoundedRectangle(cornerRadius: 7))
        .onHover { hover = $0 }
        .contextMenu {
            if !number.isEmpty {
                Button("Copy number") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(number, forType: .string)
                }
            }
        }
    }
}
