import CryptoKit
import Foundation
import Security

/// This Mac's self-signed certificate and private key, in a file only the user can read.
/// Not the Keychain: an unsigned build would be prompted again after every update.
public struct Identity: @unchecked Sendable {
    public let identity: SecIdentity
    public let fingerprint: String

    public static func loadOrCreate(in folder: URL) throws -> Identity {
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let p12 = folder.appending(path: "identity.p12")
        if !files.fileExists(atPath: p12.path) { try create(p12) }

        var items: CFArray?
        let status = SecPKCS12Import(try Data(contentsOf: p12) as CFData,
                                     [kSecImportExportPassphrase: "airoid", kSecImportToMemoryOnly: true] as CFDictionary, &items)
        guard status == errSecSuccess, let first = (items as? [[String: Any]])?.first,
              let item = first[kSecImportItemIdentity as String] else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: p12.path])
        }
        let identity = item as! SecIdentity
        var certificate: SecCertificate?
        SecIdentityCopyCertificate(identity, &certificate)
        return Identity(identity: identity, fingerprint: Self.fingerprint(of: certificate!))
    }

    public static func fingerprint(of certificate: SecCertificate) -> String {
        SHA256.hash(data: SecCertificateCopyData(certificate) as Data).map { String(format: "%02x", $0) }.joined()
    }

    private static func create(_ p12: URL) throws {
        let temp = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: temp) }
        let key = temp.appending(path: "key.pem").path, cert = temp.appending(path: "cert.pem").path, out = temp.appending(path: "id.p12")
        try openssl(["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", key, "-out", cert, "-days", "36500", "-subj", "/CN=Airoid"])
        // The password only satisfies the format; the file permissions are the protection.
        try openssl(["pkcs12", "-export", "-inkey", key, "-in", cert, "-out", out.path, "-passout", "pass:airoid"])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: out.path)
        try FileManager.default.moveItem(at: out, to: p12)
    }

    private static func openssl(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
        process.arguments = arguments
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CocoaError(.executableLoad) }
    }
}
