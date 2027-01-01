// The phone's screen in a window of its own, drawn and controlled by scrcpy over the same
// adb connection that carries call sound.
import AiroidCore
import AppKit

@MainActor
final class Mirror {
    private var processes: [String: Process] = [:]  // by package; "" is the phone's own screen
    private var starting: Set<String> = []

    func running(_ key: String) -> Bool { processes[key]?.isRunning ?? false }
    func stop(_ key: String) {
        starting.remove(key)  // one still looking for the phone must not start after all
        processes.removeValue(forKey: key)?.terminate()
    }
    /// scrcpy outlives Airoid and the link unless told: its camera and mic must not.
    func stopAll() { Set(processes.keys).union(starting).forEach(stop) }
    var ended: () -> Void = {}

    /// The phone's screen, `app` on a new screen of its own, or whatever `extra` asks scrcpy for.
    func open(model: String, title: String, app: String = "", extra: [String]? = nil) {
        if let process = processes[app], process.isRunning {
            NSRunningApplication(processIdentifier: process.processIdentifier)?.activate()
            return
        }
        guard !starting.contains(app) else { return }
        let scrcpy = ["/opt/homebrew/bin/scrcpy", "/usr/local/bin/scrcpy"].first(where: FileManager.default.isExecutableFile)
        guard let scrcpy else { return fail("Install scrcpy first: run \u{201C}brew install scrcpy\u{201D} in Terminal.") }
        guard let adb = adbPath() else { return fail("Install adb to mirror the phone.") }
        starting.insert(app)
        Task {
            // Off the main thread: the first adb command can take seconds to answer.
            let listing = await Task.detached { Self.devices(adb) }.value
            guard starting.remove(app) != nil else { return }
            guard let serial = adbSerial(in: listing, model: model) else {
                return fail("Connect the phone with USB or wireless debugging.")
            }
            run(scrcpy, adb: adb, serial: serial, title: title, app: app, extra: extra)
        }
    }

    private func run(_ scrcpy: String, adb: String, serial: String, title: String, app: String, extra: [String]?) {
        let log = URL.applicationSupportDirectory.appending(path: "Airoid/mirror\(app.isEmpty ? "" : "-extra").log")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        let output = try? FileHandle(forWritingTo: log)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: scrcpy)
        // No audio unless asked: scrcpy would take the phone's sound, and call sound is not its job.
        process.arguments = ["--serial", serial, "--window-title", title]
            + (extra ?? ["--no-audio"] + (app.isEmpty ? [] : ["--new-display", "--start-app=\(app)"]))
        // A second, different adb would restart the adb server and cut a call's sound.
        process.environment = ProcessInfo.processInfo.environment.merging(["ADB": adb]) { $1 }
        process.standardOutput = output
        process.standardError = output
        process.terminationHandler = { [weak self] process in
            Task { @MainActor in self?.ended() }
            guard process.terminationReason == .exit, process.terminationStatus != 0 else { return }
            let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            let error = text.split(separator: "\n").last { $0.hasPrefix("ERROR:") }
            Task { @MainActor in self?.fail(error.map(String.init) ?? "Screen mirroring stopped.") }
        }
        do {
            try process.run()
            processes[app] = process
            ended()  // also when something starts
        } catch {
            fail(error.localizedDescription)
        }
    }

    private func fail(_ text: String) {
        let alert = NSAlert()
        alert.messageText = "Could not mirror the phone"
        alert.informativeText = text
        NSApplication.shared.activate()
        alert.runModal()
    }

    private nonisolated static func devices(_ adb: String) -> String {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: adb)
        process.arguments = ["devices", "-l"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}
