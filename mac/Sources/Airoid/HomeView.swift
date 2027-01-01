// What the window opens on: one block for each thing Airoid does.
import SwiftUI

struct HomeView: View {
    let model: Model

    var body: some View {
        let state = model.state
        let missed = state.recents.prefix(20).filter { $0.kind == .missed }.count
        Page("Home") {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 12)], spacing: 12) {
                    open(.keypad, "Dial a number")
                    open(.recents, missed > 0 ? "\(missed) missed" : "Calls made and received")
                    open(.contacts, state.contacts.isEmpty ? "Your phone's contacts" : "\(state.contacts.count) people")
                    open(.files, "Send and receive")
                    Block(title: "Send clipboard", symbol: "doc.on.clipboard",
                          detail: model.clipboardNote ?? "Copied text, to your phone") { model.copyToPhone() }
                    Block(title: "Notifications", symbol: "bell", detail: "How they appear here") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
                    }
                    open(.settings, "Ringtone and pairing")
                }
                .padding(.horizontal, 24).padding(.bottom, 20)
            }
            .scrollIndicators(.never)
        }
    }

    private func open(_ section: Section, _ detail: String) -> some View {
        Block(title: section.rawValue, symbol: section.symbol, detail: detail) { model.section = section }
    }
}

private struct Block: View {
    let title: String
    let symbol: String
    let detail: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: symbol).font(.system(size: 22)).foregroundStyle(Color.teal)
                    .frame(height: 28).accessibilityHidden(true)
                Spacer(minLength: 12)
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(detail).font(.system(size: 11)).foregroundStyle(Color.muted).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
            .padding(14)
            .background(hover ? Color.raised : .clear, in: RoundedRectangle(cornerRadius: 10))
            .modifier(Panel())
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
    }
}
