import Foundation

/// Who may connect: the one paired phone, or a phone that shows the current one-time token.
public struct Pairing {
    private let file: URL
    public private(set) var phone: String?  // certificate fingerprint
    public private(set) var token: String?  // set only while waiting to pair

    public init(folder: URL) {
        file = folder.appending(path: "phone.txt")
        phone = try? String(contentsOf: file, encoding: .utf8)
        if phone?.isEmpty != false { forget() }
    }

    public mutating func forget() {
        try? FileManager.default.removeItem(at: file)
        phone = nil
        var random = SystemRandomNumberGenerator()
        token = (0..<16).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max, using: &random)) }.joined()
    }

    public mutating func admit(fingerprint: String, token offered: String?) throws -> Bool {
        if fingerprint == phone { return true }
        guard let token, offered == token else { return false }
        try fingerprint.write(to: file, atomically: true, encoding: .utf8)
        phone = fingerprint
        self.token = nil
        return true
    }
}
