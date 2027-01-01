import Foundation

/// Where adb is installed on this Mac, if it is.
public func adbPath() -> String? {
    [URL.homeDirectory.appending(path: "Library/Android/sdk/platform-tools/adb").path,
     "/opt/homebrew/bin/adb", "/usr/local/bin/adb"].first(where: FileManager.default.isExecutableFile)
}

/// Picks the phone out of `adb devices -l`: the one of the paired model, else the only one.
public func adbSerial(in listing: String, model: String) -> String? {
    let devices = listing.split(separator: "\n").map { $0.split(separator: " ").map(String.init) }
        .filter { $0.count > 1 && $0[1] == "device" }
    // adb writes anything but letters and digits as "_": "SM-G991B" is listed as "SM_G991B".
    let wanted = "model:" + String(model.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "_" })
    return (devices.first { $0.contains(wanted) } ?? (devices.count == 1 ? devices[0] : nil))?[0]
}
