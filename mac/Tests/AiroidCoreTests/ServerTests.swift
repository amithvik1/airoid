import Foundation
import Testing
@testable import AiroidCore

/// A stand-in phone: pins the Mac's certificate, shows its own, says hello.
private final class Phone: NSObject, URLSessionDelegate, @unchecked Sendable {
    let identity: Identity, mac: String
    init(_ identity: Identity, pins mac: String) { self.identity = identity; self.mac = mac }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge) async
        -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodClientCertificate {
            return (.useCredential, URLCredential(identity: identity.identity, certificates: nil, persistence: .none))
        }
        guard let trust = challenge.protectionSpace.serverTrust,
              let leaf = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first,
              Identity.fingerprint(of: leaf) == mac else { return (.cancelAuthenticationChallenge, nil) }
        return (.useCredential, URLCredential(trust: trust))
    }

    /// True if the Mac answered ok.
    func connects(port: UInt16, token: String?) async -> Bool {
        let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let socket = session.webSocketTask(with: URL(string: "wss://localhost:\(port)/")!)
        socket.resume()
        let hello = token.map { #"{"type":"hello","token":"\#($0)"}"# } ?? #"{"type":"hello"}"#
        do {
            try await socket.send(.string(hello))
            guard case .string(let reply) = try await socket.receive() else { return false }
            return reply.contains("ok")
        } catch { return false }
    }
}

private final class Box: @unchecked Sendable {
    private let lock = NSLock()
    private var value = Server.State()
    var state: Server.State {
        get { lock.withLock { value } }
        set { lock.withLock { value = newValue } }
    }
}

private func folder() -> URL { FileManager.default.temporaryDirectory.appending(path: "airoid-test-\(UUID().uuidString)") }

private func start(_ directory: URL) async throws -> (Server, Box) {
    let box = Box()
    let server = try Server(folder: directory) { box.state = $0 }
    try server.start(advertise: false)
    for _ in 0..<100 where box.state.port == 0 { try await Task.sleep(for: .milliseconds(50)) }
    return (server, box)
}

@Test(.timeLimit(.minutes(1))) func pairOnceThenReconnectOnlyThatPhone() async throws {
    let macFolder = folder()
    let phoneID = try Identity.loadOrCreate(in: folder()), strangerID = try Identity.loadOrCreate(in: folder())
    var (server, box) = try await start(macFolder)
    let code = try #require(box.state.pairingCode)
    let query = try #require(URLComponents(string: code)?.queryItems)
    let mac = try #require(query.first { $0.name == "fp" }?.value)
    let token = try #require(query.first { $0.name == "token" }?.value)
    let phone = Phone(phoneID, pins: mac), stranger = Phone(strangerID, pins: mac)

    #expect(await stranger.connects(port: box.state.port, token: "wrong") == false)
    #expect(await stranger.connects(port: box.state.port, token: nil) == false)
    #expect(await Phone(phoneID, pins: "00").connects(port: box.state.port, token: token) == false)
    #expect(await phone.connects(port: box.state.port, token: token))
    #expect(await stranger.connects(port: box.state.port, token: token) == false, "token works once")

    server.stop()
    (server, box) = try await start(macFolder)  // as after quitting and reopening
    #expect(box.state.pairingCode == nil)
    #expect(await phone.connects(port: box.state.port, token: nil))
    #expect(await stranger.connects(port: box.state.port, token: nil) == false)
    server.stop()
}
