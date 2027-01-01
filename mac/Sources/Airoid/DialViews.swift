import AiroidCore
import SwiftUI

/// Initials on a grey disc.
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
        .foregroundStyle(system ? .white : Color.ink)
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
        let width = system ? size : size * 1.5
        let gap: CGFloat = system ? size * 0.3 : 8
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(width), spacing: gap), count: 3), spacing: system ? size * 0.18 : 8) {
            ForEach(Self.keys, id: \.0) { key, letters in
                Button { press(key) } label: {
                    VStack(spacing: -1) {
                        Text(key).font(.system(size: size * 0.4, weight: .regular))
                        if !letters.isEmpty, size > 50 {
                            Text(letters).font(.system(size: 9, weight: .medium)).tracking(1).foregroundStyle(Color.muted)
                        }
                    }
                    .foregroundStyle(system ? Color.primary : Color.ink)
                    .frame(width: width, height: size)
                }
                .buttonStyle(KeyStyle(system: system))
            }
        }
        .fixedSize()
    }
}

/// Round in the call banner, as macOS has it; rectangular keys in the window.
private struct KeyStyle: ButtonStyle {
    let system: Bool

    func makeBody(configuration: Configuration) -> some View {
        let shape = system ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 10))
        configuration.label
            .background(system ? Color.primary.opacity(configuration.isPressed ? 0.3 : 0.1)
                               : configuration.isPressed ? Color.raised : Color.surface, in: shape)
            .contentShape(shape)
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

    /// A lone "+" is someone about to type, not a mistake yet.
    private var problem: String? { number.isEmpty || number == "+" ? nil : Server.numberProblem(number) }
    private var ready: Bool { model.canCall && Server.numberProblem(number) == nil }

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 2) {
                TextField("Enter a number", text: $number)
                    .textFieldStyle(.plain).font(.system(size: 28, weight: .regular))
                    .multilineTextAlignment(.center).focused($typing)
                    .padding(.horizontal, 28)
                    .onSubmit(call)
                    .overlay(alignment: .leading) {
                        Button { number += "+" } label: { Image(systemName: "plus") }
                            .buttonStyle(PressStyle()).foregroundStyle(Color.muted).accessibilityLabel("Plus")
                    }
                    .overlay(alignment: .trailing) {
                        if !number.isEmpty {
                            Button { number = String(number.dropLast()) } label: { Image(systemName: "delete.left") }
                                .buttonStyle(PressStyle()).foregroundStyle(Color.muted).accessibilityLabel("Delete")
                        }
                    }
                if let problem {
                    Text(problem).font(.system(size: 12)).foregroundStyle(Color.danger)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                } else {
                    Button(match.map { "\($0.name), \($0.number)" } ?? " ") { number = match?.number ?? number }
                        .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Color.accent)
                        .lineLimit(1).disabled(match == nil)
                }
            }
            .frame(width: 268)
            KeyGrid(size: 56) { number += $0 }
            Button(action: call) {
                Label("Call", systemImage: "phone.fill").font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white).frame(width: 268, height: 40)
                    .background(Color.call, in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .disabled(!ready)
            .opacity(ready ? 1 : 0.4)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { typing = true }
    }

    private func call() {
        if ready { model.dial(number) }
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
                Avatar(name: person.name, size: 72)
                Text(person.name.isEmpty ? "Unknown caller" : person.name).font(.system(size: 20, weight: .semibold))
                    .multilineTextAlignment(.center).textSelection(.enabled)
                    .padding(.bottom, 12)
                ForEach(person.numbers.filter { !$0.isEmpty }, id: \.self) { number in
                    HStack {
                        Text(number).monospacedDigit().textSelection(.enabled)
                        Spacer()
                        CircleButton(symbol: "phone.fill", label: "Call \(number)", fill: .call, ink: .white) {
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
        .scrollIndicators(.never)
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
