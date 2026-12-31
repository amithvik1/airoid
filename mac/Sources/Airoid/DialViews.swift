import AiroidCore
import SwiftUI

struct KeypadView: View {
    let model: Model
    @State private var number = ""

    private static let keys = [("1", ""), ("2", "ABC"), ("3", "DEF"), ("4", "GHI"), ("5", "JKL"), ("6", "MNO"),
                               ("7", "PQRS"), ("8", "TUV"), ("9", "WXYZ"), ("*", ""), ("0", "+"), ("#", "")]
    private var canCall: Bool { model.state.connected && model.state.call == nil && !number.isEmpty }

    var body: some View {
        VStack(spacing: 18) {
            TextField("Enter a number", text: $number)
                .textFieldStyle(.plain).font(.system(size: 28)).multilineTextAlignment(.center)
                .frame(maxWidth: 280)
                .onSubmit(call)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(64), spacing: 20), count: 3), spacing: 12) {
                ForEach(Self.keys, id: \.0) { key, letters in
                    Button { number += key } label: {
                        VStack(spacing: 0) {
                            Text(key).font(.title)
                            if !letters.isEmpty { Text(letters).font(.caption2).foregroundStyle(.secondary) }
                        }
                        .frame(width: 64, height: 64)
                        .background(.quaternary, in: Circle()).contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack(spacing: 20) {
                Button { number += "+" } label: { Text("+").font(.title).frame(width: 64, height: 56) }
                    .accessibilityLabel("Plus")
                Button(action: call) {
                    Image(systemName: "phone.fill").font(.title2).foregroundStyle(.white)
                        .frame(width: 64, height: 56)
                        .background(.green, in: Capsule()).opacity(canCall ? 1 : 0.4)
                }
                .disabled(!canCall).accessibilityLabel("Call")
                Button { number = String(number.dropLast()) } label: {
                    Image(systemName: "delete.left").font(.title2).frame(width: 64, height: 56)
                }
                .disabled(number.isEmpty).accessibilityLabel("Delete")
            }
            .buttonStyle(.plain)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func call() {
        if canCall { model.dial(number) }
    }
}

struct ContactsView: View {
    let model: Model
    @State private var search = ""

    var body: some View {
        List(found, id: \.self) { contact in
            HStack(spacing: 10) {
                Image(systemName: "person.crop.circle.fill").font(.title).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading) {
                    Text(contact.name).lineLimit(1)
                    Text(contact.number).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Button { model.dial(contact.number, name: contact.name) } label: { Image(systemName: "phone.fill") }
                    .buttonStyle(.borderless)
                    .disabled(!model.state.connected || model.state.call != nil)
                    .accessibilityLabel("Call \(contact.name)")
            }
            .padding(.vertical, 2)
        }
        .searchable(text: $search, prompt: "Name or number")
        .overlay {
            if found.isEmpty {
                if search.isEmpty {
                    ContentUnavailableView("No Contacts", systemImage: "person.crop.circle",
                                           description: Text("They appear once your phone is connected."))
                } else {
                    ContentUnavailableView.search(text: search)
                }
            }
        }
        .onAppear { model.loadContacts() }
        .onChange(of: model.state.connected) { model.loadContacts() }
    }

    private var found: [Server.Contact] {
        if search.isEmpty { return model.state.contacts }
        let digits = search.filter(\.isNumber)
        return model.state.contacts.filter {
            $0.name.localizedStandardContains(search)
                || (!digits.isEmpty && $0.number.filter(\.isNumber).contains(digits))
        }
    }
}
