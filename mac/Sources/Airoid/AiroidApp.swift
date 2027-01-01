import AiroidCore
import AVFoundation
import CoreImage.CIFilterBuiltins
import SwiftUI
import UserNotifications

private extension NSPasteboard.PasteboardType {
    /// What password managers put beside a password, so that it is not kept.
    static let concealed = Self("org.nspasteboard.ConcealedType")
}

@MainActor @Observable
final class Model {
    var state = Server.State()
    private var server: Server?
    private let popup = CallPopup()
    private var audio: CallAudio?
    private let banners = Banners()
    private let mirroring = Mirror()
    private let screen = ScreenMirror()
    var notes: [Server.Note] = []  // the phone's latest notifications, newest first; never saved
    var clipboardNote: String?  // what happened to the last "send clipboard"
    var audioProblem: String?
    var section = Section.home
    var pausedUntil: Date?  // notifications make no banner until then
    var followPhoneQuiet = UserDefaults.standard.object(forKey: "followPhoneQuiet") as? Bool ?? true {
        didSet { UserDefaults.standard.set(followPhoneQuiet, forKey: "followPhoneQuiet") }
    }
    // Pinned text is kept between launches, the rest only while Airoid runs.
    var clips = (UserDefaults.standard.stringArray(forKey: "pinnedClips") ?? []).map { Server.Clip(text: $0, pinned: true) } {
        didSet { UserDefaults.standard.set(clips.filter(\.pinned).map(\.text), forKey: "pinnedClips") }
    }
    private var seenCopy = NSPasteboard.general.changeCount
    var onPhone = false { didSet { followCall() } }  // the call's sound was moved back to the phone
    var held = false { didSet { if held != oldValue { server?.hold(held) } } }
    var feeds: Set<Feed> = []  // what is coming from the phone's camera and microphone
    private let ring = Ring()
    private var hotKey: HotKey?
    var paused: Bool { pausedUntil.map { $0 > Date() } ?? false }
    var muted = false { didSet { audio?.setMuted(muted) } }

    init() {
        Look.shared.apply()
        watchClipboard()
        keepCable()
        mirroring.ended = { [weak self] in
            guard let self else { return }
            feeds = Set(Feed.allCases.filter { self.mirroring.running($0.rawValue) })
        }
        hotKey = HotKey { [weak self] in self?.listClips() }
        // The add-ons that live outside the window follow their switches, from launch on.
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.followAddons() }
        }
        Task { followAddons() }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.mirroring.stopAll() }
        }
        AVCaptureDevice.requestAccess(for: .audio) { _ in }  // ask now, not during a call
        UNUserNotificationCenter.current().delegate = banners
        Banners.register()
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }
        do {
            let server = try Server(folder: URL.applicationSupportDirectory.appending(path: "Airoid"), onClipboard: { [weak self] text, sensitive in
                Task { @MainActor in
                    self?.received {
                        $0.setString(text, forType: .string)
                        if sensitive { $0.setData(Data(), forType: .concealed) }
                    }
                    if !sensitive && UserDefaults.standard.bool(forKey: Addon.clipboardHistory.key) { self?.remember(text) }
                    // Any app on the phone can send: nothing changes here without saying so.
                    self?.announce("Text from your phone is on the clipboard")
                }
            }, onImage: { [weak self] url in
                Task { @MainActor in
                    if let image = NSImage(contentsOf: url) {
                        self?.received { $0.writeObjects([image]) }
                        self?.announce("Picture from your phone is on the clipboard")
                    }
                    try? FileManager.default.removeItem(at: url)
                }
            }, onLink: { [weak self] url in
                // Opened only by a click on the banner: any app on the phone can send a link.
                Task { @MainActor in
                    Banners.offer(url)
                    self?.keep(Server.Note(app: "Airoid", title: "Link from your phone", text: url.absoluteString,
                                           key: "", canReply: false))
                }
            }, onNotification: { [weak self] note in
                Task { @MainActor in
                    guard let self else { return }
                    // Quiet or not, it is listed on Home. Airoid's own failure notes have no key and always show.
                    if note.key.isEmpty || !(self.paused || self.followPhoneQuiet && self.state.quiet) { Banners.show(note) }
                    self.keep(note)
                }
            }, onVideo: { [weak self] data in
                // The main queue, not a task: pictures must stay in order.
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        if let data { self?.screen.show(data) } else { self?.screen.end() }
                    }
                }
            }) { [weak self] state in
                Task { @MainActor in
                    guard let self else { return }
                    if self.state.connected && !state.connected { self.mirroring.stopAll() }
                    self.announceFiles(state.transfers)
                    self.state = state
                    self.followCall()
                    self.popup.update(self)
                }
            }
            try server.start(port: 47653)
            self.server = server
            banners.act = { [weak self] key, reply in
                Task { @MainActor in self?.act(on: key, reply: reply) }
            }
        } catch {
            state.error = error.localizedDescription
        }
    }

    func mirror() {
        screen.open(title: state.title) { [weak self] in self?.server?.mirrorScreen(false) }
        server?.mirrorScreen(true)
    }
    func mirrorAdvanced() { mirroring.open(model: state.phoneName, title: state.title) }
    private func announce(_ title: String, _ text: String = "") {
        Banners.show(Server.Note(app: "Airoid", title: title, text: text, key: "", canReply: false))
    }

    private func announceFiles(_ transfers: [Server.Transfer]) {
        let before = Set(state.transfers.filter { $0.state == .finished }.map(\.id))
        for file in transfers where file.incoming && file.state == .finished && !before.contains(file.id) {
            // A picture for the clipboard is announced as that.
            guard file.url?.deletingLastPathComponent().path != FileManager.default.temporaryDirectory.path else { continue }
            announce("Saved to Downloads", file.name)
        }
    }

    private func followAddons() {
        hotKey?.enable(UserDefaults.standard.bool(forKey: Addon.clipboardHistory.key))
        ring.show(UserDefaults.standard.bool(forKey: Addon.ring.key), self)
        if !UserDefaults.standard.bool(forKey: Addon.camera.key) {
            for feed in Feed.allCases { mirroring.stop(feed.rawValue) }
        }
    }

    /// The history as a menu under the pointer.
    private func listClips() {
        let menu = NSMenu()
        for clip in (clips.filter(\.pinned) + clips.filter { !$0.pinned }).prefix(20) {
            let line = clip.text.split(whereSeparator: \.isNewline).joined(separator: " ")
            menu.addItem(ActionItem(String(line.prefix(60))) { [weak self] in self?.copy(clip.text) })
        }
        if clips.isEmpty { menu.addItem(NSMenuItem(title: "Nothing copied yet", action: nil, keyEquivalent: "")) }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    /// While the cable add-on is on, lets the phone reach this Mac down the USB cable.
    private func keepCable() {
        Task.detached {
            while true {
                if UserDefaults.standard.bool(forKey: Addon.usb.key), let adb = adbPath() {
                    let process = Process()
                    process.executableURL = URL(fileURLWithPath: adb)
                    process.arguments = ["-d", "reverse", "tcp:47653", "tcp:47653"]
                    process.standardOutput = FileHandle.nullDevice
                    process.standardError = FileHandle.nullDevice
                    if (try? process.run()) != nil { process.waitUntilExit() }
                }
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    func media(_ action: String = "") { server?.media(action) }
    func toggleQuiet() { server?.setQuiet(!state.quiet) }
    func chooseWallpaper() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        NSApplication.shared.activate()
        if panel.runModal() == .OK, let url = panel.url { server?.send(files: [url], use: "wall") }
    }

    func toggle(_ feed: Feed) {
        if feeds.contains(feed) { mirroring.stop(feed.rawValue) } else {
            mirroring.open(model: state.phoneName, title: feed.title, app: feed.rawValue, extra: feed.arguments)
        }
    }
    func open(_ app: Server.PhoneApp) { mirroring.open(model: state.phoneName, title: app.name, app: app.id) }
    func loadApps() { server?.requestApps() }

    /// Whatever is copied: files go over as files, a picture lands on the phone's clipboard, and a
    /// web address can also be opened there.
    func copyToPhone() {
        let board = NSPasteboard.general
        let files = (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        let text = board.string(forType: .string) ?? ""
        if !state.connected { note("No phone connected") }
        else if !files.isEmpty {
            send(files)
            note("Sending to your phone")
        } else if text.utf16.count > 20_000 { note("Too long. Send it as a file") }
        else if !text.isEmpty {
            let sensitive = board.types?.contains(.concealed) == true
            server?.sendClipboard(text, sensitive: sensitive)
            if !sensitive, let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
               ["http", "https"].contains(url.scheme) { server?.openOnPhone(url) }
            note("Sent to your phone")
        } else if let image = NSImage(pasteboard: board), let tiff = image.tiffRepresentation,
                  let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            let file = FileManager.default.temporaryDirectory.appending(path: "clipboard-\(UUID().uuidString).png")
            guard (try? png.write(to: file)) != nil else { return note("Could not read the picture") }
            server?.send(files: [file], use: "clip")
            note("Sending the picture")
        } else { note("Nothing copied") }
    }

    private func note(_ text: String) {
        clipboardNote = text
        Task {
            try? await Task.sleep(for: .seconds(3))
            clipboardNote = nil
        }
    }

    /// Puts something from the phone on the clipboard without the watcher sending it straight back.
    private func received(_ write: (NSPasteboard) -> Void) {
        NSPasteboard.general.clearContents()
        write(NSPasteboard.general)
        seenCopy = NSPasteboard.general.changeCount
    }

    /// For the two clipboard add-ons. macOS has no "copied" event, so it is looked at every second.
    private func watchClipboard() {
        Task { [weak self] in
            while let self {
                try? await Task.sleep(for: .seconds(1))
                let history = UserDefaults.standard.bool(forKey: Addon.clipboardHistory.key)
                let auto = UserDefaults.standard.bool(forKey: Addon.autoClipboard.key)
                let board = NSPasteboard.general
                guard board.changeCount != seenCopy else { continue }
                seenCopy = board.changeCount
                // Password managers mark what must not be kept or passed on.
                let hidden = [NSPasteboard.PasteboardType.concealed.rawValue, "org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType"]
                guard history || auto, !(board.types ?? []).contains(where: { hidden.contains($0.rawValue) }),
                      let text = board.string(forType: .string), !text.isEmpty, text.utf16.count <= 20_000 else { continue }
                if history { remember(text) }
                if auto { server?.sendClipboard(text, quiet: true) }
            }
        }
    }

    private func remember(_ text: String) { clips = Server.history(clips, adding: text) }
    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
    func sendClip(_ text: String) { server?.sendClipboard(text) }
    func clearClips() { clips.removeAll { !$0.pinned } }
    func pin(_ clip: Server.Clip) {
        if let index = clips.firstIndex(of: clip) { clips[index].pinned.toggle() }
    }

    func loadPhotos(offset: Int = 0) { server?.requestPhotos(offset: offset) }
    func save(_ photos: [Server.Photo]) {
        for photo in photos { server?.fetchPhoto(photo.id) }
        section = .files  // where its progress shows
    }
    func openFolder(_ path: String) { server?.requestFolder(path) }
    func saveFile(_ path: String) {
        server?.fetchFile(path)
        section = .files
    }

    private func keep(_ note: Server.Note) {
        notes = Array(([note] + notes.filter { $0.id != note.id }).prefix(30))
    }

    /// Replies to a phone notification, or clears it on the phone when there is no reply.
    func act(on key: String, reply: String?) {
        if let reply { server?.reply(to: key, text: reply) } else { server?.dismiss(key) }
        notes.removeAll { $0.key == key }
    }

    func pairNewPhone() {
        notes = []
        clips = []
        mirroring.stopAll()
        server?.pairNewPhone()
    }
    func dial(_ number: String, name: String = "") { server?.dial(number, name: name) }
    func loadContacts() { server?.requestContacts() }
    func loadMessages() { server?.requestMessages() }
    func sendText(_ text: String, to number: String) { server?.sendText(text, to: number) }

    /// Holds banners back for `time`, or until resumed; nil resumes.
    func pause(for time: Duration?) {
        pausedUntil = time.map { $0 == .zero ? .distantFuture : Date() + TimeInterval($0.components.seconds) }
        guard let until = pausedUntil, until != .distantFuture else { return }
        Task {
            try? await Task.sleep(for: .seconds(until.timeIntervalSinceNow))
            if pausedUntil == until { pausedUntil = nil }
        }
    }
    func clearRecents() { server?.clearRecents() }
    /// A folder goes as a zip of itself: the transfer itself only knows files.
    func send(_ files: [URL]) {
        let server = server
        Task.detached {
            server?.send(files: files.map { $0.hasDirectoryPath || (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
                ? zipped($0) ?? $0 : $0 })
        }
    }
    func clearTransfers() { server?.clearTransfers() }
    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        NSApplication.shared.activate()
        if panel.runModal() == .OK { send(panel.urls) }
    }
    func tone(_ digit: String) { server?.tone(digit) }
    var canCall: Bool { state.connected && state.call == nil }
    /// Sound is on the Mac exactly while a call answered here is running.
    private func followCall() {
        if state.call?.answered == nil {
            audio?.stop()
            audio = nil
            audioProblem = nil
            muted = false
            if state.call == nil {
                if onPhone { onPhone = false }
                held = false
            }
        } else if onPhone {
            audio?.stop()
            audio = nil
            audioProblem = nil
        } else if audio == nil {
            for feed in [Feed.microphone, .sound] { mirroring.stop(feed.rawValue) }
            let server = server
            let audio = CallAudio(model: state.phoneName, onLive: { server?.mutePhone($0) }) { [weak self] problem in
                Task { @MainActor in self?.audioProblem = problem }
            }
            audio.setMuted(muted)
            audio.start()
            self.audio = audio
        }
    }

    func search() { server?.search() }
    func answer() { server?.answer() }
    func end() { server?.end() }
}

/// The phone's notifications, shown as the Mac's own. macOS settings decide how, or whether at all.
private final class Banners: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    var act: @Sendable (_ key: String, _ reply: String?) -> Void = { _, _ in }  // nil reply: clear it

    static func register() {
        let clear = UNNotificationAction(identifier: "clear", title: "Clear on phone")
        let reply = UNTextInputNotificationAction(identifier: "reply", title: "Reply", textInputButtonTitle: "Send",
                                                  textInputPlaceholder: "Message")
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: "plain", actions: [clear], intentIdentifiers: []),
            UNNotificationCategory(identifier: "chat", actions: [reply, clear], intentIdentifiers: []),
        ])
    }

    static func show(_ note: Server.Note) {
        let content = UNMutableNotificationContent()
        content.title = note.title.isEmpty ? note.app : note.title
        content.subtitle = note.title.isEmpty ? "" : note.app
        content.body = note.text
        if !note.key.isEmpty {
            content.categoryIdentifier = note.canReply ? "chat" : "plain"
            content.userInfo = ["key": note.key]
        }
        // The phone's key as the identifier, so an update replaces its banner.
        let id = note.key.isEmpty ? UUID().uuidString : note.key
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    static func offer(_ url: URL) {
        let content = UNMutableNotificationContent()
        content.title = "Open link from your phone?"
        content.body = url.absoluteString
        content.userInfo = ["url": url.absoluteString]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        if let link = response.notification.request.content.userInfo["url"] as? String, let url = URL(string: link) {
            if response.actionIdentifier == UNNotificationDefaultActionIdentifier { NSWorkspace.shared.open(url) }
            return
        }
        guard let key = response.notification.request.content.userInfo["key"] as? String else { return }
        if let typed = response as? UNTextInputNotificationResponse, !typed.userText.isEmpty { act(key, typed.userText) }
        else if response.actionIdentifier == "clear" { act(key, nil) }
    }

    // Also while Airoid is the app in front.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner, .list] }
}

@main
struct AiroidApp: App {
    @State private var model = Model()

    var body: some Scene {
        MenuBarExtra("Airoid", systemImage: "waveform") {
            Text(model.state.connected ? "\(model.state.title), connected" : "Not connected")
            Divider()
            OpenWindowButton(title: "Open Airoid") {}
            OpenWindowButton(title: "Settings…") { model.section = .settings }
            if model.state.connected {
                Button("Mirror Screen") { model.mirror() }
                Button("Advanced Mirroring") { model.mirrorAdvanced() }
                Button("Send Files…") { model.chooseFiles() }
                Button("Send Clipboard to Phone") { model.copyToPhone() }
            }
            PauseMenu(model: model)
            if !model.notes.isEmpty {
                Menu("Notifications") {
                    ForEach(model.notes.prefix(8)) { note in
                        Button(String("\(note.title.isEmpty ? note.app : note.title): \(note.text)".prefix(60))) {
                            model.copy(note.text)
                        }
                    }
                }
            }
            if !model.state.connected { Button("Search for Phone") { model.search() } }
            Button("Quit") { NSApplication.shared.terminate(nil) }
        }
        Window("Airoid", id: "main") {
            MainView(model: model)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 720, height: 660)
        .windowResizability(.contentMinSize)
        .defaultLaunchBehavior(.presented)
    }
}

struct PauseMenu: View {
    let model: Model
    var body: some View {
        if model.paused {
            Button("Resume notifications") { model.pause(for: nil) }
        } else {
            Menu("Pause notifications") {
                Button("For 1 hour") { model.pause(for: .seconds(3600)) }
                Button("Until I resume") { model.pause(for: .zero) }
            }
        }
    }
}

private func zipped(_ folder: URL) -> URL? {
    let into = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    guard (try? FileManager.default.createDirectory(at: into, withIntermediateDirectories: true)) != nil else { return nil }
    let zip = into.appending(path: folder.lastPathComponent + ".zip")
    let ditto = Process()
    ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
    ditto.arguments = ["-c", "-k", "--keepParent", folder.path, zip.path]
    guard (try? ditto.run()) != nil else { return nil }
    ditto.waitUntilExit()
    return ditto.terminationStatus == 0 ? zip : nil
}

private struct OpenWindowButton: View {
    let title: String
    let first: () -> Void
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button(title) {
            first()
            openWindow(id: "main")
            NSApplication.shared.activate()
        }
    }
}
