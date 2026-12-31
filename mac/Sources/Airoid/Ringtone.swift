import AppKit

/// The chosen ringtone is a file path; empty means ring silently.
enum Ringtone {
    static let key = "ringtone"
    static let standard = "/System/Library/PrivateFrameworks/ToneLibrary.framework/Versions/A/Resources/Ringtones/Reflection.m4r"

    static var selected: String { UserDefaults.standard.string(forKey: key) ?? standard }

    static func name(_ path: String) -> String { URL(filePath: path).deletingPathExtension().lastPathComponent }

    /// Apple's ringtones and alert sounds, the user's own, and `current` if it is from elsewhere.
    static func choices(including current: String) -> [String] {
        let folders = [URL(filePath: standard).deletingLastPathComponent(),
                       URL(filePath: "/System/Library/Sounds"),
                       URL.homeDirectory.appending(path: "Library/Sounds")]
        var all = folders.flatMap { folder in
            ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
                .filter { ["m4r", "aiff", "wav", "mp3", "m4a", "caf"].contains($0.pathExtension.lowercased()) }
                .map(\.path).sorted()
        }
        if !current.isEmpty, !all.contains(current) { all.append(current) }
        return all
    }

    static func sound(_ path: String) -> NSSound? {
        if path.isEmpty { return nil }
        // A file that has since gone must not leave calls silent.
        return NSSound(contentsOfFile: path, byReference: true) ?? NSSound(named: "Glass")
    }
}
