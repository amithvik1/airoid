// Looks and sounds like the banner macOS shows when an iPhone rings.
import AiroidCore
import SwiftUI

@MainActor
final class CallPopup {
    private var panel: NSPanel?
    private var ringtone: NSSound?

    func update(_ model: Model) {
        ring(model.state.call.map { $0.answered == nil && !$0.outgoing } ?? false)
        guard model.state.call != nil else {
            if let panel { slideOut(panel) }
            panel = nil
            return
        }
        if panel != nil { return }  // the view follows the model by itself

        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        let view = FirstClickView(rootView: CallView(model: model))
        panel.contentView = view
        panel.setContentSize(view.fittingSize)
        if let screen = NSScreen.main?.visibleFrame {
            panel.setFrameTopLeftPoint(NSPoint(x: screen.maxX - view.fittingSize.width - 4, y: screen.maxY - 4))
        }
        let home = panel.frame
        panel.alphaValue = 0
        panel.setFrame(home.offsetBy(dx: travel, dy: 0), display: false)
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.38
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(home, display: true)
        }
        self.panel = panel
        // The keypad makes the banner taller: grow downwards from the same corner.
        view.rootView.resized = { [weak panel, weak view] in
            DispatchQueue.main.async {
                guard let panel, let view else { return }
                let size = view.fittingSize, frame = panel.frame
                panel.setFrame(NSRect(x: frame.minX, y: frame.maxY - size.height, width: size.width, height: size.height),
                               display: true)
            }
        }
    }

    /// How far the banner comes in from the right, like a macOS notification.
    private var travel: CGFloat { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 360 }

    private func slideOut(_ panel: NSPanel) {
        panel.ignoresMouseEvents = true
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.24
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
            panel.animator().setFrame(panel.frame.offsetBy(dx: travel, dy: 0), display: true)
        }, completionHandler: { MainActor.assumeIsolated { panel.close() } })
    }

    private func ring(_ on: Bool) {
        if !on {
            ringtone?.stop()
            ringtone = nil
        } else if ringtone == nil {
            ringtone = Ringtone.sound(Ringtone.selected)
            ringtone?.loops = true
            ringtone?.play()
        }
    }
}

/// Buttons work on the first click although the panel never takes focus.
private final class FirstClickView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct CallView: View {
    let model: Model
    var resized: () -> Void = {}
    @State private var keypad = false
    @State private var typed = ""
    @State private var last: Server.Call?  // kept so the banner does not blank while it slides away

    var body: some View {
        let call = model.state.call ?? last
        VStack(spacing: 12) {
            banner(call)
            if keypad, call?.answered != nil {
                Text(typed.isEmpty ? " " : typed).font(.system(.title3, design: .rounded)).lineLimit(1).truncationMode(.head)
                KeyGrid(size: 48, system: true) { typed += $0; model.tone($0) }
                    .transition(.opacity)
            }
        }
        .padding(14)
        .frame(width: 344)
        .modifier(BannerBackground())
        .padding(12)  // room for the shadow
        .animation(.smooth(duration: 0.3), value: call?.answered)
        .animation(.easeOut(duration: 0.2), value: keypad)
        .onChange(of: keypad) { resized() }
        .onChange(of: model.state.call, initial: true) { if let now = model.state.call { last = now } }
    }

    private func banner(_ call: Server.Call?) -> some View {
        HStack(spacing: 12) {
            Avatar(name: call?.name ?? "", size: 44, system: true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title(call)).font(.headline).lineLimit(1)
                Group {
                    if let problem = model.audioProblem {
                        Text(problem).lineLimit(2)
                    } else if let answered = call?.answered {
                        Text(answered, style: .timer).monospacedDigit()
                    } else {
                        Text(call?.outgoing == true ? "Calling…" : "from \(model.state.phoneName)").lineLimit(1)
                    }
                }
                .font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if call?.answered != nil {
                round("mic.slash.fill", model.muted ? Color.accentColor : Color.gray, model.muted ? "Unmute" : "Mute") { model.muted.toggle() }
                round("circle.grid.3x3.fill", keypad ? Color.accentColor : Color.gray,
                      keypad ? "Hide keypad" : "Keypad") { keypad.toggle() }
            }
            let ringing = call?.answered == nil && call?.outgoing != true
            round("phone.down.fill", Color.red, ringing ? "Decline" : "Hang up") { model.end() }
            if ringing { round("phone.fill", Color.green, "Answer") { model.answer() } }
        }
    }

    private func title(_ call: Server.Call?) -> String {
        guard let call else { return "" }
        if !call.name.isEmpty { return call.name }
        return call.number.isEmpty ? "Unknown caller" : call.number
    }

    private func round(_ symbol: String, _ color: Color, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 40, height: 40).background(color, in: Circle()).contentShape(Circle())
        }
        .buttonStyle(.plain).accessibilityLabel(label).help(label)
    }
}

private struct BannerBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.glassEffect(.regular, in: .rect(cornerRadius: 24))
        } else {
            content.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
                .materialActiveAppearance(.active)
                .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
        }
    }
}
