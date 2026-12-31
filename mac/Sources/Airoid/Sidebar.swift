import AiroidCore
import SwiftUI

/// What the list has selected.
enum Pick: Hashable {
    case person(Server.Contact)
    case recent(UUID)
}

struct Sidebar: View {
    let model: Model
    @Binding var pick: Pick?
    @State private var showing = Showing.recents
    @State private var search = ""

    private enum Showing: String, CaseIterable { case recents = "Recents", contacts = "Contacts" }

    var body: some View {
        List(selection: $pick) {
            if showing == .recents {
                ForEach(recents) { recent in
                    row(name: recent.name.isEmpty ? recent.number : recent.name, number: recent.number,
                        missed: recent.kind == .missed) {
                        Label(recent.date.formatted(date: Calendar.current.isDateInToday(recent.date) ? .omitted : .abbreviated,
                                                    time: Calendar.current.isDateInToday(recent.date) ? .shortened : .omitted),
                              systemImage: recent.kind.symbol)
                            .accessibilityLabel("\(recent.kind.title), \(recent.date.formatted())")
                    }
                    .tag(Pick.recent(recent.id))
                }
            } else {
                ForEach(contacts, id: \.self) { person in
                    row(name: person.name, number: person.numbers.first ?? "", missed: false) {
                        Text(person.numbers.count == 1 ? person.numbers[0] : "\(person.numbers.count) numbers")
                    }
                    .tag(Pick.person(person))
                }
            }
        }
        .contextMenu(forSelectionType: Pick.self) { picked in
            if let number = number(of: picked.first) {
                Button("Call") { call(picked.first) }.disabled(!model.canCall)
                Button("Copy Number") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(number, forType: .string)
                }
            }
        } primaryAction: { call($0.first) }  // double-click
        .overlay { empty }
        .safeAreaInset(edge: .top) {
            Picker("List", selection: $showing) {
                ForEach(Showing.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().padding(.horizontal, 10).padding(.bottom, 4)
        }
        .safeAreaInset(edge: .bottom) { status }
        .searchable(text: $search, placement: .sidebar, prompt: "Name or number")
    }

    private func row(name: String, number: String, missed: Bool, @ViewBuilder detail: () -> some View) -> some View {
        HStack(spacing: 10) {
            Avatar(name: name)
            VStack(alignment: .leading, spacing: 1) {
                Text(name.isEmpty ? "Unknown caller" : name).lineLimit(1)
                    .foregroundStyle(missed ? Color.red : Color.primary)
                detail().font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 3)
    }

    @ViewBuilder private var empty: some View {
        if showing == .recents ? recents.isEmpty : contacts.isEmpty {
            if !search.isEmpty {
                ContentUnavailableView.search(text: search)
            } else if showing == .recents {
                ContentUnavailableView("No Recent Calls", systemImage: "clock",
                                       description: Text("Calls show up here while your phone is connected."))
            } else {
                ContentUnavailableView("No Contacts", systemImage: "person.crop.circle",
                                       description: Text("They appear once your phone is connected."))
            }
        }
    }

    private var status: some View {
        HStack(spacing: 6) {
            Circle().fill(model.state.connected ? .green : .secondary).frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text(model.state.connected ? model.state.phoneName : "Waiting for your phone").lineLimit(1)
            Spacer()
            if !model.state.connected { Button("Search Again") { model.search() }.buttonStyle(.link) }
        }
        .font(.callout)
        .padding(12)
    }

    private var recents: [Server.Recent] {
        model.state.recents.filter { matches($0.name, [$0.number]) }
    }

    private var contacts: [Server.Contact] {
        model.state.contacts.filter { matches($0.name, $0.numbers) }
    }

    private func matches(_ name: String, _ numbers: [String]) -> Bool {
        if search.isEmpty { return true }
        let digits = search.filter(\.isNumber)
        return name.localizedStandardContains(search)
            || (!digits.isEmpty && numbers.contains { $0.filter(\.isNumber).contains(digits) })
    }

    private func number(of pick: Pick?) -> String? {
        let number: String? = switch pick {
        case .person(let person): person.numbers.first
        case .recent(let id): model.state.recents.first { $0.id == id }?.number
        case nil: nil
        }
        return number?.isEmpty == false ? number : nil
    }

    private func call(_ pick: Pick?) {
        if model.canCall, let number = number(of: pick) { model.dial(number) }
    }
}
