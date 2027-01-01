// A graphite (or paper) Mac utility: flat surfaces, one accent for what is selected or primary, green only to call.
import AiroidCore
import SwiftUI

/// The owner's choice of light or dark and of accent. Views that read it redraw when it changes.
@MainActor @Observable
final class Look {
    static let shared = Look()
    static let presets: [(name: String, color: Int)] = [
        ("Lime", 0xB0E298), ("Mint", 0x9ED4C3), ("Sage", 0xAFC8A4), ("Sky", 0xA9C8E8), ("Lavender", 0xBFB3E3),
        ("Rose", 0xE8B4C0), ("Peach", 0xEFC3A4),
    ]

    var mode = UserDefaults.standard.string(forKey: "appearance") ?? "system" {
        didSet {
            UserDefaults.standard.set(mode, forKey: "appearance")
            apply()
        }
    }
    var accent = UserDefaults.standard.object(forKey: "accent") as? Int ?? presets[0].color {
        didSet { UserDefaults.standard.set(accent, forKey: "accent") }
    }

    /// nil follows the Mac's own setting.
    func apply() {
        NSApplication.shared.appearance = switch mode {
        case "light": NSAppearance(named: .aqua)
        case "dark": NSAppearance(named: .darkAqua)
        default: nil
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
    /// One colour for light, one for dark.
    private static func either(_ light: Int, _ dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
    static let ground = either(0xF4F4F5, 0x1D1D1D)
    static let surface = either(0xFFFFFF, 0x272727)
    static let raised = either(0xE8E8EB, 0x363636)
    static let ink = either(0x1D1D1F, 0xECEDEF)
    static let line = ink.opacity(0.1)
    static let muted = either(0x606066, 0x9E9E9E)
    static let call = Color(hex: 0x34B36A)
    static let danger = either(0xC2343A, 0xF06A6E)

    @MainActor static var accent: Color {
        let picked = Look.shared.accent
        return either(Tint.legible(picked, on: 0xFFFFFF), Tint.legible(picked, on: 0x272727))
    }
    @MainActor static var onAccent: Color {
        let picked = Look.shared.accent
        return either(Tint.ink(on: Tint.legible(picked, on: 0xFFFFFF)), Tint.ink(on: Tint.legible(picked, on: 0x272727)))
    }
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
        .foregroundStyle(on ? Color.accent : Color.raised)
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
            .foregroundStyle(go ? Color.onAccent : Color.ink)
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(go ? Color.accent : Color.raised, in: RoundedRectangle(cornerRadius: 7))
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

/// One choice of a few, side by side. The system's segmented control clashes with the rest.
struct Segments: View {
    let label: String
    let options: [(value: String, title: String)]
    @Binding var selection: String

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                let on = option.value == selection
                Button { selection = option.value } label: {
                    Text(option.title).font(.system(size: 12, weight: .medium))
                        .foregroundStyle(on ? Color.onAccent : Color.muted)
                        .padding(.horizontal, 14).padding(.vertical, 5)
                        .background(on ? Color.accent : .clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(PressStyle()).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Color.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.line))
        .fixedSize()
        .accessibilityElement(children: .contain).accessibilityLabel(label)
    }
}
