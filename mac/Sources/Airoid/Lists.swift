// Recents and Contacts.
import AiroidCore
import SwiftUI

struct RecentsView: View {
    let model: Model
    let open: (Server.Contact) -> Void
    @State private var search = ""

    var body: some View {
        let shown = model.state.recents.filter { matches(search, $0.name, [$0.number]) }
        Page("Recents") {
            SearchField(text: $search)
            Rows(empty: shown.isEmpty ? (search.isEmpty ? "Calls show up here while your phone is connected." : "No match.") : nil) {
                ForEach(shown) { recent in
                    let name = recent.name.isEmpty ? recent.number : recent.name
                    PersonRow(model: model, name: name, number: recent.number, missed: recent.kind == .missed) {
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
        Page("Contacts") {
            SearchField(text: $search)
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

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.muted)
            TextField("Name or number", text: $text).textFieldStyle(.plain)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Color.raised, in: Capsule())
        .padding(.horizontal, 24)
    }
}

/// A scrolling list of rows, or a line saying why there are none.
struct Rows<Content: View>: View {
    let empty: String?
    @ViewBuilder let content: Content

    var body: some View {
        if let empty {
            Text(empty).foregroundStyle(Color.muted).multilineTextAlignment(.center)
                .padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 2) { content }.padding(.horizontal, 16).padding(.bottom, 16)
            }
        }
    }
}

private struct PersonRow<Detail: View>: View {
    let model: Model
    let name: String
    let number: String
    let missed: Bool
    @ViewBuilder let detail: Detail
    let open: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 12) {
            Button(action: open) {
                HStack(spacing: 12) {
                    Avatar(name: name, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name.isEmpty ? "Unknown caller" : name).font(.system(size: 14, weight: .medium)).lineLimit(1)
                            .foregroundStyle(missed ? Color.danger : Color.ink)
                        detail.font(.system(size: 12)).foregroundStyle(Color.muted).lineLimit(1)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            CircleButton(symbol: "phone.fill", label: "Call \(name)") { model.dial(number, name: name) }
                .disabled(!model.canCall || number.isEmpty)
        }
        .padding(8)
        .background(hover ? Color.surface : .clear, in: RoundedRectangle(cornerRadius: 12))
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
