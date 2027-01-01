// Add-ons that live outside the window: the phone's camera and sound through scrcpy, a global
// shortcut for clipboard history, the floating ring, and moving earbuds to this Mac.
import AiroidCore
import AppKit
import Carbon.HIToolbox
import IOBluetooth
import SwiftUI

/// What scrcpy can take from the phone besides its screen. The raw value names its process.
enum Feed: String, CaseIterable {
    case front = ":front", back = ":back", microphone = ":microphone", sound = ":sound"

    var title: String {
        switch self {
        case .front: "Front camera"
        case .back: "Back camera"
        case .microphone: "Phone microphone"
        case .sound: "Phone sound"
        }
    }
    var detail: String {
        switch self {
        case .front, .back: "In a window. Capture that window to use it in other apps."
        case .microphone: "Plays what the phone hears through this Mac."
        case .sound: "Music and video from the phone play here instead."
        }
    }
    var arguments: [String] {
        switch self {
        case .front: ["--no-audio", "--video-source=camera", "--camera-facing=front"]
        case .back: ["--no-audio", "--video-source=camera", "--camera-facing=back"]
        case .microphone: ["--no-video", "--no-window", "--audio-source=mic"]
        case .sound: ["--no-video", "--no-window"]
        }
    }
}

struct CameraView: View {
    let model: Model

    var body: some View {
        Page("Camera and sound") {
            VStack(spacing: 0) {
                ForEach(Feed.allCases, id: \.self) { feed in
                    let on = model.feeds.contains(feed)
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(feed.title).font(.system(size: 13))
                            Text(feed.detail).font(.system(size: 11)).foregroundStyle(Color.muted)
                        }
                        Spacer()
                        Button(on ? "Stop" : "Start") { model.toggle(feed) }.buttonStyle(PillStyle(go: !on))
                            .disabled(!on && (!model.state.connected || model.state.call != nil))
                    }
                    .padding(.vertical, 10)
                }
            }
            .padding(.horizontal, 14)
            .modifier(Panel())
            .padding(.horizontal, 24)
            Spacer()
        }
    }
}

/// Option-Command-V anywhere. Carbon is still the only way to a global shortcut without asking for
/// permission to watch the keyboard.
@MainActor
final class HotKey {
    private var key: EventHotKeyRef?
    private static var action: () -> Void = {}

    init(_ action: @escaping () -> Void) {
        Self.action = action
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            MainActor.assumeIsolated { HotKey.action() }
            return noErr
        }, 1, &kind, nil, nil)
    }

    func enable(_ on: Bool) {
        if on, key == nil {
            RegisterEventHotKey(UInt32(kVK_ANSI_V), UInt32(cmdKey | optionKey),
                                EventHotKeyID(signature: 0x4149_524F, id: 1), GetApplicationEventTarget(), 0, &key)
        } else if !on, let key {
            UnregisterEventHotKey(key)
            self.key = nil
        }
    }
}

/// A menu item that runs a closure.
final class ActionItem: NSMenuItem {
    private var run: () -> Void = {}
    convenience init(_ title: String, _ run: @escaping () -> Void) {
        self.init(title: title, action: #selector(fire), keyEquivalent: "")
        self.run = run
        target = self
    }
    @objc private func fire() { run() }
}

/// The floating button. Files dropped on it go to the phone; a click lists what else it can do.
@MainActor
final class Ring {
    private var panel: NSPanel?

    func show(_ on: Bool, _ model: Model) {
        guard on else {
            panel?.close()
            panel = nil
            return
        }
        guard panel == nil, let screen = NSScreen.main?.visibleFrame else { return }
        let panel = NSPanel(contentRect: NSRect(x: screen.maxX - 72, y: screen.midY, width: 56, height: 56),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.isMovableByWindowBackground = true
        panel.contentView = NSHostingView(rootView: RingView(model: model))
        panel.orderFrontRegardless()
        self.panel = panel
    }
}

private struct RingView: View {
    let model: Model
    @State private var over = false

    var body: some View {
        Menu {
            Button("Send clipboard") { model.copyToPhone() }
            Button("Send files\u{2026}") { model.chooseFiles() }
            Button("Mirror screen") { model.mirror() }
            if !model.clips.isEmpty {
                Menu("Copy again") {
                    ForEach(model.clips.prefix(10), id: \.text) { clip in
                        Button(String(clip.text.prefix(40))) { model.copy(clip.text) }
                    }
                }
            }
            PauseMenu(model: model)
        } label: {
            Image(systemName: "waveform").font(.system(size: 20, weight: .semibold))
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .foregroundStyle(Color.onAccent)
        .frame(width: 52, height: 52)
        .background(Color.accent, in: Circle())
        .scaleEffect(over ? 1.07 : 1)
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            guard model.state.connected, !files.isEmpty else { return false }
            model.send(files)
            return true
        } isTargeted: { over = $0 }
        .accessibilityLabel("Airoid quick actions")
    }
}

/// Paired headphones, which this Mac can take over or let go. Android has no such door from its side.
enum Earbuds {
    static func paired() -> [IOBluetoothDevice] {
        (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? [])
            .filter { $0.deviceClassMajor == BluetoothDeviceClassMajor(kBluetoothDeviceClassMajorAudio) }
    }

    static func toggle(_ device: IOBluetoothDevice) {
        let address = device.addressString
        // Connecting can take seconds.
        Task.detached {
            guard let device = IOBluetoothDevice(addressString: address) else { return }
            if device.isConnected() { device.closeConnection() } else { device.openConnection() }
        }
    }
}

struct EarbudsMenu: View {
    @State private var devices: [IOBluetoothDevice] = []

    var body: some View {
        Menu {
            ForEach(devices, id: \.addressString) { device in
                Button((device.isConnected() ? "Give back " : "Use ") + (device.name ?? "headphones")) { Earbuds.toggle(device) }
            }
            if devices.isEmpty { Text("No headphones paired with this Mac") }
        } label: {
            Label("Earbuds", systemImage: "earbuds")
        }
        .menuStyle(.button).buttonStyle(.plain).font(.system(size: 13))
        .padding(.horizontal, 8).padding(.vertical, 6)
        .onAppear { devices = Earbuds.paired() }
        .onHover { if $0 { devices = Earbuds.paired() } }
    }
}
