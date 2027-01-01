// The phone's screen in a window of its own, drawn and controlled by scrcpy over the same
// adb connection that carries call sound.
import AiroidCore
import AppKit

@MainActor
final class Mirror {
    private var process: Process?
    private var starting = false

    func open(model: String, title: String) {
        if let process, process.isRunning {
            NSRunningApplication(processIdentifier: process.processIdentifier)?.activate()
            return
        }
        guard !starting else { return }
        let scrcpy = ["/opt/homebrew/bin/scrcpy", "/usr/local/bin/scrcpy"].first(where: FileManager.default.isExecutableFile)
        guard let scrcpy else { return fail("Install scrcpy first: run \u{201C}brew install scrcpy\u{201D} in Terminal.") }
        guard let adb = adbPath() else { return fail("Install adb to mirror the phone.") }
        starting = true
        Task {
            // Off the main thread: the first adb command can take seconds to answer.
            let listing = await Task.detached { Self.devices(adb) }.value
            starting = false
            guard let serial = adbSerial(in: listing, model: model) else {
                return fail("Connect the phone with USB or wireless debugging.")
            }
            run(scrcpy, adb: adb, serial: serial, title: title)
        }
    }

    private func run(_ scrcpy: String, adb: String, serial: String, title: String) {
        let log = URL.applicationSupportDirectory.appending(path: "Airoid/mirror.log")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        let output = try? FileHandle(forWritingTo: log)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: scrcpy)
        // No audio: scrcpy would take the phone's sound, and call sound is not its job.
        process.arguments = ["--serial", serial, "--no-audio", "--window-title", title]
        // A second, different adb would restart the adb server and cut a call's sound.
        process.environment = ProcessInfo.processInfo.environment.merging(["ADB": adb]) { $1 }
        process.standardOutput = output
        process.standardError = output
        process.terminationHandler = { [weak self] process in
            guard process.terminationReason == .exit, process.terminationStatus != 0 else { return }
            let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            let error = text.split(separator: "\n").last { $0.hasPrefix("ERROR:") }
            Task { @MainActor in self?.fail(error.map(String.init) ?? "Screen mirroring stopped.") }
        }
        do {
            try process.run()
            self.process = process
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
