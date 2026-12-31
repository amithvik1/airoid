// The look of docs/design/ui.html, shared with the phone: near black, one teal signal.
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
    static let ground = Color(hex: 0x08090A)
    static let surface = Color(hex: 0x101113)
    static let raised = Color(hex: 0x1C1E21)
    static let line = Color(hex: 0x282B2F)
    static let ink = Color(hex: 0xF2F4F5)
    static let muted = Color(hex: 0x8B9299)
    static let teal = Color(hex: 0x3BE3DB)
    static let danger = Color(hex: 0xFF5D63)
    static let onTeal = Color(hex: 0x031416)
}

extension ShapeStyle where Self == LinearGradient {
    static var signal: LinearGradient {
        LinearGradient(colors: [.teal, Color(hex: 0x14AAFF)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

extension AnyTransition {
    /// The old screen leaves quickly, then the new one settles in, so the two never muddle.
    static func fadeThrough(y: CGFloat = 0) -> AnyTransition {
        .asymmetric(insertion: .opacity.combined(with: .offset(y: y)).animation(.smooth(duration: 0.3).delay(0.07)),
                    removal: .opacity.animation(.easeOut(duration: 0.08)))
    }
    /// A card that comes in from the side and goes back the same way.
    static func slide(x: CGFloat) -> AnyTransition {
        .asymmetric(insertion: .opacity.combined(with: .offset(x: x)).animation(.smooth(duration: 0.32).delay(0.05)),
                    removal: .opacity.combined(with: .offset(x: x)).animation(.easeIn(duration: 0.14)))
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
        .foregroundStyle(on ? AnyShapeStyle(.signal) : AnyShapeStyle(Color.line))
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

/// The phone's pill buttons: `go` for the one thing to do, plain for the rest.
struct PillStyle: ButtonStyle {
    var go = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(go ? Color.onTeal : Color.ink)
            .padding(.horizontal, 18).padding(.vertical, 9)
            .background(go ? AnyShapeStyle(.signal) : AnyShapeStyle(Color.raised), in: Capsule())
            .opacity(!enabled ? 0.35 : configuration.isPressed ? 0.6 : 1)
            .contentShape(Capsule())
    }
}

/// A round button holding one symbol.
struct CircleButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = 32
    var fill = AnyShapeStyle(Color.raised)
    var ink = Color.teal
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size * 0.4, weight: .semibold)).foregroundStyle(ink)
                .frame(width: size, height: size).background(fill, in: Circle()).contentShape(Circle())
                .opacity(enabled ? 1 : 0.35)
        }
        .buttonStyle(PressStyle()).accessibilityLabel(label).help(label)
    }
}
