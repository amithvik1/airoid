// The call popups of docs/design/ui.html: top right, over whatever is on screen.
import AiroidCore
import SwiftUI

@MainActor
final class CallPopup {
    private var panel: NSPanel?

    func update(_ model: Model) {
        guard model.state.call != nil else {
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
        let view = FirstClickView(rootView: CallView(model: model))
        panel.contentView = view
        panel.setContentSize(view.fittingSize)
        if let screen = NSScreen.main?.visibleFrame {
            panel.setFrameTopLeftPoint(NSPoint(x: screen.maxX - view.fittingSize.width - 16, y: screen.maxY - 16))
        }
        panel.orderFrontRegardless()
        NSSound(named: "Glass")?.play()
        self.panel = panel
    }
}

/// Buttons work on the first click although the panel never takes focus.
private final class FirstClickView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct CallView: View {
    let model: Model

    var body: some View {
        let call = model.state.call
        VStack(alignment: .leading, spacing: 4) {
            Wave(on: true)
            Text(title(call)).font(.system(size: 24, weight: .semibold)).lineLimit(1).padding(.top, 10)
            Group {
                if let answered = call?.answered {
                    Text(answered, style: .timer)
                } else if call?.name.isEmpty == false {
                    Text(call?.number ?? "")
                } else {
                    Text("Incoming call")
                }
            }
            .monospacedDigit().foregroundStyle(Color.muted)
            HStack(spacing: 10) {
                if call?.answered == nil {
                    pill("Decline", text: Color(hex: 0x1C0304), fill: AnyShapeStyle(Color(hex: 0xFF5D63))) { model.end() }
                    pill("Answer", text: Color(hex: 0x061605), fill: AnyShapeStyle(LinearGradient(
                        colors: [Color(hex: 0xA8E63D), .teal], startPoint: .topLeading, endPoint: .bottomTrailing))) { model.answer() }
                } else {
                    pill("Hang up", text: Color(hex: 0x1C0304), fill: AnyShapeStyle(Color(hex: 0xFF5D63))) { model.end() }
                }
            }
            .padding(.top, 16)
        }
        .foregroundStyle(Color(hex: 0xF2F4F5))
        .padding(22)
        .frame(width: 340, alignment: .leading)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color.line))
        .preferredColorScheme(.dark)
    }

    private func title(_ call: Server.Call?) -> String {
        guard let call else { return "" }
        if !call.name.isEmpty { return call.name }
        return call.number.isEmpty ? "Unknown caller" : call.number
    }

    private func pill(_ label: String, text: Color, fill: AnyShapeStyle, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.system(size: 14, weight: .semibold)).foregroundStyle(text)
                .frame(maxWidth: .infinity).padding(.vertical, 10)
                .background(fill, in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
