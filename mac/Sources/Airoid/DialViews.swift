import AiroidCore
import SwiftUI

/// Initials in teal on a dark disc.
struct Avatar: View {
    let name: String
    var size: CGFloat = 32
    var system = false  // as macOS draws it, for the call banner

    var body: some View {
        let initials = name.split(separator: " ").prefix(2).compactMap(\.first).filter(\.isLetter)
        Group {
            if initials.isEmpty {
                Image(systemName: "person.fill").font(.system(size: size * 0.42))
            } else {
                Text(String(initials).uppercased()).font(.system(size: size * 0.36, weight: .semibold, design: .rounded))
            }
        }
        .foregroundStyle(system ? .white : Color.teal)
        .frame(width: size, height: size)
        .background(system ? AnyShapeStyle(Color.gray.gradient) : AnyShapeStyle(Color.raised), in: Circle())
        .accessibilityHidden(true)
    }
}

/// The twelve keys, for dialling and for menus during a call.
struct KeyGrid: View {
    var size: CGFloat = 64
    var system = false
    let press: (String) -> Void

    private static let keys = [("1", ""), ("2", "ABC"), ("3", "DEF"), ("4", "GHI"), ("5", "JKL"), ("6", "MNO"),
                               ("7", "PQRS"), ("8", "TUV"), ("9", "WXYZ"), ("*", ""), ("0", "+"), ("#", "")]

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(size), spacing: size * 0.3), count: 3), spacing: size * 0.18) {
            ForEach(Self.keys, id: \.0) { key, letters in
                Button { press(key) } label: {
                    VStack(spacing: -1) {
                        Text(key).font(.system(size: size * 0.4, weight: .light, design: .rounded))
                        if !letters.isEmpty, size > 50 {
                            Text(letters).font(.system(size: 9, weight: .semibold)).tracking(1.5).foregroundStyle(Color.muted)
                        }
                    }
                    .foregroundStyle(system ? Color.primary : Color.ink)
                    .frame(width: size, height: size)
                }
                .buttonStyle(KeyStyle(system: system))
            }
        }
    }
}

private struct KeyStyle: ButtonStyle {
    let system: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(system ? AnyShapeStyle(Color.primary.opacity(configuration.isPressed ? 0.3 : 0.1))
                               : AnyShapeStyle(configuration.isPressed ? Color.teal.opacity(0.28) : Color.raised.opacity(0.6)),
                        in: Circle())
            .contentShape(Circle())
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
                    .buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(Color.teal)
                    .lineLimit(1).disabled(match == nil)
            }
            .frame(maxWidth: 300)
            KeyGrid { number += $0 }
            HStack(spacing: 19) {
                CircleButton(symbol: "plus", label: "Plus", size: 64, fill: AnyShapeStyle(.clear), ink: .muted) { number += "+" }
                CircleButton(symbol: "phone.fill", label: "Call", size: 64, fill: AnyShapeStyle(.signal), ink: .onTeal, action: call)
                    .disabled(!model.canCall || number.isEmpty)
                CircleButton(symbol: "delete.left", label: "Delete", size: 64, fill: AnyShapeStyle(.clear), ink: .muted) {
                    number = String(number.dropLast())
                }
                .disabled(number.isEmpty)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { typing = true }
    }

    private func call() {
        if model.canCall, !number.isEmpty { model.dial(number) }
    }
}

/// Someone picked from a list: who they are, their numbers, and the calls with them.
struct PersonView: View {
    let model: Model
    let person: Server.Contact
    let back: () -> Void

    private var calls: [Server.Recent] {
        let keys = Set(person.numbers.map(Server.numberKey))
        return Array(model.state.recents.filter { keys.contains(Server.numberKey($0.number)) }.prefix(20))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                Avatar(name: person.name, size: 88)
                Text(person.name.isEmpty ? "Unknown caller" : person.name).font(.system(size: 24, weight: .semibold))
                    .multilineTextAlignment(.center).textSelection(.enabled)
                    .padding(.bottom, 12)
                ForEach(person.numbers.filter { !$0.isEmpty }, id: \.self) { number in
                    HStack {
                        Text(number).monospacedDigit().textSelection(.enabled)
                        Spacer()
                        CircleButton(symbol: "phone.fill", label: "Call \(number)", fill: AnyShapeStyle(.signal), ink: .onTeal) {
                            model.dial(number, name: person.name)
                        }
                        .disabled(!model.canCall)
                    }
                    .padding(.vertical, 6)
                    .overlay(alignment: .bottom) { Rectangle().fill(Color.line).frame(height: 1) }
                }
                ForEach(calls) { call in
                    HStack {
                        Label(call.kind.title, systemImage: call.kind.symbol)
                            .foregroundStyle(call.kind == .missed ? Color.danger : Color.muted)
                        Spacer()
                        Text(call.date.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(Color.muted)
                    }
                    .font(.system(size: 12))
                }
            }
            .padding(32)
            .frame(maxWidth: 440)
            .frame(maxWidth: .infinity)
        }
        .overlay(alignment: .topLeading) {
            CircleButton(symbol: "chevron.left", label: "Back", action: back).padding(16)
                .keyboardShortcut(.cancelAction)
        }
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
