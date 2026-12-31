import AiroidCore
import SwiftUI

struct KeypadView: View {
    let model: Model
    @State private var number = ""

    private var canCall: Bool { model.state.connected && model.state.call == nil && !number.isEmpty }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                TextField("Number", text: $number)
                    .textFieldStyle(.roundedBorder).font(.title2).multilineTextAlignment(.center)
                    .onSubmit(call)
                Button { number = String(number.dropLast()) } label: { Image(systemName: "delete.left") }
                    .buttonStyle(.plain).disabled(number.isEmpty).accessibilityLabel("Delete")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(56), spacing: 16), count: 3), spacing: 10) {
                ForEach(["1", "2", "3", "4", "5", "6", "7", "8", "9", "*", "0", "#"], id: \.self) { key in
                    Button { number += key } label: {
                        Text(key).font(.title2).frame(width: 56, height: 56)
                            .background(Color.line, in: Circle()).contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack(spacing: 16) {
                Button("+") { number += "+" }.accessibilityLabel("Plus")
                Button(action: call) { Label("Call", systemImage: "phone.fill") }
                    .buttonStyle(.borderedProminent).tint(.green).disabled(!canCall)
            }
            .controlSize(.large)
        }
    }

    private func call() {
        if canCall { model.dial(number) }
    }
}

struct ContactsView: View {
    let model: Model
    @State private var search = ""

    var body: some View {
        VStack(spacing: 8) {
            TextField("Search name or number", text: $search).textFieldStyle(.roundedBorder)
            if found.isEmpty {
                Text(model.state.contacts.isEmpty ? "No contacts from the phone yet." : "No match.")
                    .foregroundStyle(Color.muted).frame(maxHeight: .infinity)
            } else {
                List(found, id: \.self) { contact in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(contact.name).lineLimit(1)
                            Text(contact.number).font(.caption).foregroundStyle(Color.muted)
                        }
                        Spacer()
                        Button { model.dial(contact.number, name: contact.name) } label: { Image(systemName: "phone.fill") }
                            .disabled(!model.state.connected || model.state.call != nil)
                            .accessibilityLabel("Call \(contact.name)")
                    }
                }
                .scrollContentBackground(.hidden)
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
