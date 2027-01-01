// Looks and sounds like the banner macOS shows when an iPhone rings.
import AiroidCore
import SwiftUI

@MainActor
final class CallPopup {
    private var panel: NSPanel?
    private var ringtone: NSSound?
    private var resizing: NSObjectProtocol?

    func update(_ model: Model) {
        ring(model.state.call.map { $0.answered == nil && !$0.outgoing } ?? false)
        guard model.state.call != nil else {
            resizing.map(NotificationCenter.default.removeObserver)
            panel?.close()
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
        let slid = Slid()
        let view = FirstClickView(rootView: CallView(model: model, slid: slid))
        view.swiped = { slid.away = true }
        panel.contentView = view
        panel.setContentSize(view.fittingSize)
        place(panel)
        // The content also resizes the window by itself, growing to the right and off the screen.
        resizing = NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: panel,
                                                          queue: .main) { [weak self, weak panel] _ in
            MainActor.assumeIsolated { if let panel { self?.place(panel) } }
        }
        panel.orderFrontRegardless()
        self.panel = panel
        // The keypad makes the banner taller and the tab makes it small.
        view.rootView.resized = { [weak self, weak panel, weak view] in
            DispatchQueue.main.async {
                guard let panel, let view else { return }
                panel.setContentSize(view.fittingSize)
                self?.place(panel)
            }
        }
    }

    /// The top right corner of the screen, whatever size the banner is now.
    private func place(_ panel: NSPanel) {
        guard let screen = NSScreen.main?.visibleFrame else { return }
        panel.setFrameTopLeftPoint(NSPoint(x: screen.maxX - panel.frame.width - 4, y: screen.maxY - 4))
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

/// Whether the banner has been pushed off the screen, leaving its tab.
@MainActor @Observable
private final class Slid {
    var away = false
}

/// Buttons work on the first click although the panel never takes focus.
private final class FirstClickView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    var swiped: () -> Void = {}
    private var travelled: CGFloat = 0
    // Two fingers to the right on the trackpad, as for the Mac's own banners.
    override func scrollWheel(with event: NSEvent) {
        if event.phase == .began { travelled = 0 }
        travelled += event.scrollingDeltaX
        if travelled > 60 { swiped() }
    }
}

private struct CallView: View {
    let model: Model
    @Bindable var slid: Slid
    @State private var more = false  // hold, sound and keypad, behind the arrow
    @State private var keypad = false
    @State private var typed = ""
    @State private var pulled: CGFloat = 0  // how far the banner is being dragged
    var resized: () -> Void = {}

    var body: some View {
        Group {
            if slid.away { tab } else { whole }
        }
        .onChange(of: slid.away) { resized() }
    }

    /// What is left at the screen's edge: a click brings the banner back.
    private var tab: some View {
        Button { slid.away = false } label: {
            Image(systemName: "phone.fill").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 40, height: 40).background(Color.green, in: Circle()).contentShape(Circle())
        }
        .buttonStyle(.plain).accessibilityLabel("Show the call").help("Show the call")
        .padding(8)
    }

    private var whole: some View {
        let call = model.state.call
        return VStack(spacing: 12) {
            banner(call)
            if more, call?.answered != nil {
                HStack(spacing: 20) {
                    round(model.held ? "play.fill" : "pause.fill", model.held ? Color.accentColor : Color.gray,
                          model.held ? "Resume" : "Hold") { model.held.toggle() }
                    round(model.onPhone ? "laptopcomputer" : "iphone", model.onPhone ? Color.accentColor : Color.gray,
                          model.onPhone ? "Sound to Mac" : "Sound to phone") { model.onPhone.toggle() }
                    round("circle.grid.3x3.fill", keypad ? Color.accentColor : Color.gray,
                          keypad ? "Hide keypad" : "Keypad") { keypad.toggle() }
                }
            }
            if more, keypad, call?.answered != nil {
                Text(typed.isEmpty ? " " : typed).font(.system(.title3, design: .rounded)).lineLimit(1).truncationMode(.head)
                KeyGrid(size: 48, system: true) { typed += $0; model.tone($0) }
            }
        }
        .padding(14)
        .frame(width: 344)
        .modifier(BannerBackground())
        .padding(12)  // room for the shadow
        .offset(x: pulled)
        .gesture(DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { pulled = max(0, $0.translation.width) }
            .onEnded {
                if $0.translation.width > 80 { slid.away = true }
                pulled = 0
            })
        .onChange(of: call?.answered != nil) { resized() }
        .onChange(of: more) { resized() }
        .onChange(of: keypad) { resized() }
    }

    private func banner(_ call: Server.Call?) -> some View {
        HStack(spacing: 12) {
            Avatar(name: call?.name ?? "", size: 44, system: true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title(call)).font(.headline).lineLimit(1)
                Group {
                    if let problem = model.audioProblem {
                        Text(problem).lineLimit(2)
                    } else if model.held {
                        Text("On hold")
                    } else if let answered = call?.answered {
                        Text(answered, style: .timer).monospacedDigit()
                    } else {
                        Text(call?.outgoing == true ? "Calling…" : "from \(model.state.title)").lineLimit(1)
                    }
                }
                .font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if call?.answered != nil {
                round("mic.slash.fill", model.muted ? Color.accentColor : Color.gray, model.muted ? "Unmute" : "Mute") { model.muted.toggle() }
                round(more ? "chevron.up" : "chevron.down", Color.gray, more ? "Fewer options" : "More options") { more.toggle() }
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
