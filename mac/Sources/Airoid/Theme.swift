// A graphite Mac utility: flat surfaces, one teal for what is selected or primary, green only to call.
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
    static let ground = Color(hex: 0x1E1F22)
    static let surface = Color(hex: 0x28292D)
    static let raised = Color(hex: 0x36383D)
    static let line = Color.white.opacity(0.08)
    static let ink = Color(hex: 0xECEDEF)
    static let muted = Color(hex: 0x9B9EA5)
    static let teal = Color(hex: 0x5CC8BE)
    static let call = Color(hex: 0x34B36A)
    static let danger = Color(hex: 0xF06A6E)
    static let onTeal = Color(hex: 0x0B2624)
}

/// The desktop showing through, as in Finder's sidebar.
struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// A rounded panel that groups rows.
struct Panel: ViewModifier {
    func body(content: Content) -> some View {
        content.background(Color.surface, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.line))
    }
}

/// The waveform: flat without a phone, raised while connected.
struct Wave: View {
    let on: Bool
    var height: CGFloat = 44

    var body: some View {
        HStack(spacing: height * 0.11) {
            ForEach(Array([0.32, 0.64, 1, 0.64, 0.32].enumerated()), id: \.offset) { _, tall in
                Capsule().frame(width: height * 0.11, height: height * (on ? tall : 0.11))
            }
        }
        .foregroundStyle(on ? Color.teal : Color.raised)
        .frame(height: height)
        .animation(.spring(duration: 0.5), value: on)
        .accessibilityHidden(true)
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// `go` for the one thing to do on a screen, plain for the rest.
struct PillStyle: ButtonStyle {
    var go = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(go ? Color.onTeal : Color.ink)
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(go ? Color.teal : Color.raised, in: RoundedRectangle(cornerRadius: 7))
            .opacity(!enabled ? 0.35 : configuration.isPressed ? 0.7 : 1)
            .contentShape(Rectangle())
    }
}

/// A round button holding one symbol.
struct CircleButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = 28
    var fill = Color.raised
    var ink = Color.ink
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size * 0.42, weight: .medium)).foregroundStyle(ink)
                .frame(width: size, height: size).background(fill, in: Circle()).contentShape(Circle())
                .opacity(enabled ? 1 : 0.35)
        }
        .buttonStyle(PressStyle()).accessibilityLabel(label).help(label)
    }
}
