import AiroidCore
import SwiftUI

/// A monogram, as Contacts draws one.
struct Avatar: View {
    let name: String
    var size: CGFloat = 32

    var body: some View {
        let initials = name.split(separator: " ").prefix(2).compactMap(\.first).filter(\.isLetter)
        Group {
            if initials.isEmpty {
                Image(systemName: "person.fill").font(.system(size: size * 0.5))
            } else {
                Text(String(initials).uppercased()).font(.system(size: size * 0.4, weight: .medium, design: .rounded))
            }
        }
        .foregroundStyle(.white)
        .frame(width: size, height: size)
        .background(Color.gray.gradient, in: Circle())
        .accessibilityHidden(true)
    }
}

/// The twelve keys, for dialling and for menus during a call.
struct KeyGrid: View {
    var size: CGFloat = 64
    let press: (String) -> Void

    private static let keys = [("1", ""), ("2", "ABC"), ("3", "DEF"), ("4", "GHI"), ("5", "JKL"), ("6", "MNO"),
                               ("7", "PQRS"), ("8", "TUV"), ("9", "WXYZ"), ("*", ""), ("0", "+"), ("#", "")]

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(size), spacing: size * 0.3), count: 3), spacing: size * 0.18) {
            ForEach(Self.keys, id: \.0) { key, letters in
                Button { press(key) } label: {
                    VStack(spacing: -2) {
                        Text(key).font(.system(size: size * 0.4, design: .rounded))
                        if !letters.isEmpty, size > 50 {
                            Text(letters).font(.system(size: 9, weight: .semibold)).tracking(1.5).foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: size, height: size)
                    .modifier(KeyFace())
                    .contentShape(Circle())
                }
                .buttonStyle(PressStyle())
            }
        }
    }
}

private struct KeyFace: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.glassEffect(.regular.interactive(), in: .circle)
        } else {
            content.background(.quaternary, in: Circle())
        }
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
    }
}

struct CallButton: View {
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "phone.fill").font(.title2).foregroundStyle(.white)
                .frame(width: 64, height: 64).background(.green.gradient, in: Circle())
                .opacity(enabled ? 1 : 0.35).contentShape(Circle())
        }
        .buttonStyle(PressStyle()).disabled(!enabled).accessibilityLabel("Call").help("Call")
    }
}

struct KeypadView: View {
    let model: Model
    @Binding var number: String
    @FocusState private var typing: Bool

    /// Who the typed digits could be.
    private var match: (name: String, number: String)? {
        let typed = number.filter(\.isNumber)
        guard typed.count >= 3 else { return nil }
        for person in model.state.contacts {
            if let found = person.numbers.first(where: { $0.filter(\.isNumber).contains(typed) }) { return (person.name, found) }
        }
        return nil
    }

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 4) {
                TextField("Enter a number", text: $number)
                    .textFieldStyle(.plain).font(.system(size: 32, weight: .light, design: .rounded))
                    .multilineTextAlignment(.center).focused($typing)
                    .onSubmit(call)
                Button(match.map { "\($0.name), \($0.number)" } ?? " ") { number = match?.number ?? number }
                    .buttonStyle(.link).lineLimit(1).disabled(match == nil)
            }
            .frame(maxWidth: 300)
            KeyGrid { number += $0 }
            HStack(spacing: 19) {
                Button { number += "+" } label: { Text("+").font(.title).frame(width: 64, height: 64) }
                    .accessibilityLabel("Plus")
                CallButton(enabled: model.canCall && !number.isEmpty, action: call)
                Button { number = String(number.dropLast()) } label: {
                    Image(systemName: "delete.left").font(.title2).frame(width: 64, height: 64)
                }
                .disabled(number.isEmpty).accessibilityLabel("Delete")
            }
            .buttonStyle(PressStyle()).foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { typing = true }
    }

    private func call() {
        if model.canCall, !number.isEmpty { model.dial(number) }
    }
}

/// Someone picked in the list: who they are, their numbers, and the calls with them.
struct PersonView: View {
    let model: Model
    let person: Server.Contact

    private var calls: [Server.Recent] {
        let keys = Set(person.numbers.map(Server.numberKey))
        return Array(model.state.recents.filter { keys.contains(Server.numberKey($0.number)) }.prefix(20))
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                Avatar(name: person.name, size: 88)
                Text(person.name.isEmpty ? "Unknown caller" : person.name).font(.title.bold())
                    .multilineTextAlignment(.center).textSelection(.enabled)
            }
            .padding(.top, 24)
            details
        }
    }

    private var details: some View {
        Form {
            Section {
                ForEach(person.numbers.filter { !$0.isEmpty }, id: \.self) { number in
                    LabeledContent {
                        Button { model.dial(number, name: person.name) } label: { Image(systemName: "phone.fill") }
                            .disabled(!model.canCall).accessibilityLabel("Call \(number)").help("Call")
                    } label: {
                        Text(number).textSelection(.enabled)
                    }
                }
            }
            if !calls.isEmpty {
                Section("Recent calls") {
                    ForEach(calls) { call in
                        LabeledContent(call.kind.title, value: call.date.formatted(date: .abbreviated, time: .shortened))
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

extension Server.Recent.Kind {
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .incoming: "phone.arrow.down.left"
        case .outgoing: "phone.arrow.up.right"
        case .missed: "phone.down"
        }
    }
}
