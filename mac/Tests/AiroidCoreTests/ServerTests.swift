import Foundation
import Testing
import os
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

/// The socket of a paired phone, kept open.
private func open(_ phone: Phone, port: UInt16, token: String) async throws -> URLSessionWebSocketTask {
    let session = URLSession(configuration: .ephemeral, delegate: phone, delegateQueue: nil)
    let socket = session.webSocketTask(with: URL(string: "wss://localhost:\(port)/")!)
    socket.resume()
    try await socket.send(.string(#"{"type":"hello","token":"\#(token)"}"#))
    _ = try await socket.receive()
    return socket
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
    let server = try Server(folder: directory, power: { nil }) { box.state = $0 }  // no extra message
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

    #expect(query.first { $0.name == "port" }?.value == "\(box.state.port)")
    #expect(query.first { $0.name == "host" }?.value?.split(separator: ".").count == 4)
    #expect(await stranger.connects(port: box.state.port, token: "wrong") == false)
    #expect(await stranger.connects(port: box.state.port, token: nil) == false)
    #expect(await Phone(phoneID, pins: "00").connects(port: box.state.port, token: token) == false)
    #expect(await phone.connects(port: box.state.port, token: token))
    let address = try String(contentsOf: macFolder.appending(path: "phone-address.txt"), encoding: .utf8)
    #expect(address.contains("1"), "kept, to call out to the phone later: \(address)")
    #expect(await stranger.connects(port: box.state.port, token: token) == false, "token works once")

    server.stop()
    (server, box) = try await start(macFolder)  // as after quitting and reopening
    #expect(box.state.pairingCode == nil)
    #expect(await phone.connects(port: box.state.port, token: nil))
    #expect(await stranger.connects(port: box.state.port, token: nil) == false)
    server.stop()
}

@Test(.timeLimit(.minutes(1))) func callsReachTheMacAndAnswersReachThePhone() async throws {
    let (server, box) = try await start(folder())
    defer { server.stop() }
    let code = try #require(box.state.pairingCode)
    let query = try #require(URLComponents(string: code)?.queryItems)
    let phone = Phone(try Identity.loadOrCreate(in: folder()), pins: try #require(query.first { $0.name == "fp" }?.value))
    let socket = try await open(phone, port: box.state.port, token: try #require(query.first { $0.name == "token" }?.value))

    func report(_ state: String) async throws {
        try await socket.send(.string(#"{"type":"call","state":"\#(state)","name":"Priya","number":"123"}"#))
    }
    func until(_ done: (Server.Call?) -> Bool) async throws {
        while !done(box.state.call) { try await Task.sleep(for: .milliseconds(20)) }
    }
    func command() async throws -> String {
        guard case .string(let text) = try await socket.receive() else { return "" }
        return text
    }

    _ = try await command()  // the request for contacts

    try await report("ringing")
    try await until { $0?.name == "Priya" && $0?.answered == nil }
    server.answer()
    #expect(try await command().contains("answer"))
    try await report("active")
    try await until { $0?.answered != nil }
    server.end()
    #expect(try await command().contains("end"))
    try await report("idle")
    try await until { $0 == nil }

    try await report("ringing")
    try await until { $0 != nil }
    try await report("active")  // answered on the phone itself
    try await until { $0 == nil }
}

@Test(.timeLimit(.minutes(1))) func diallingAndContacts() async throws {
    let (server, box) = try await start(folder())
    defer { server.stop() }
    let code = try #require(box.state.pairingCode)
    let query = try #require(URLComponents(string: code)?.queryItems)
    let phone = Phone(try Identity.loadOrCreate(in: folder()), pins: try #require(query.first { $0.name == "fp" }?.value))
    let socket = try await open(phone, port: box.state.port, token: try #require(query.first { $0.name == "token" }?.value))

    func until(_ done: (Server.State) -> Bool) async throws {
        while !done(box.state) { try await Task.sleep(for: .milliseconds(20)) }
    }
    func command() async throws -> String {
        guard case .string(let text) = try await socket.receive() else { return "" }
        return text
    }

    #expect(try await command().contains("contacts"), "asked for on connecting")
    try await socket.send(.string(#"{"type":"contacts","first":"1","list":"Priya\t123\n"}"#))
    try await socket.send(.string(#"{"type":"contacts","list":"Ravi\t456\n"}"#))
    try await until { $0.contacts.map(\.name) == ["Priya", "Ravi"] }

    server.dial("123", name: "Priya")
    #expect(try await command().contains("dial"))
    try await socket.send(.string(#"{"type":"call","state":"idle"}"#))  // left over: ignored
    try await socket.send(.string(#"{"type":"call","state":"active"}"#))
    try await until { $0.call?.name == "Priya" && $0.call?.answered != nil }
    try await socket.send(.string(#"{"type":"call","state":"idle"}"#))
    try await until { $0.call == nil }

    server.dial("999")
    _ = try await command()
    try await socket.send(.string(#"{"type":"call","state":"idle","failed":"1"}"#))
    try await until { $0.call == nil && $0.dialProblem != nil }
    try await socket.send(.string(#"{"type":"call","state":"active"}"#))  // a call made on the phone
    try await socket.send(.string(#"{"type":"contacts","first":"1","list":""}"#))
    try await until { $0.contacts.isEmpty }
    #expect(box.state.call == nil, "a failed dial must not claim the next call")
    try await socket.send(.string(#"{"type":"call","state":"idle"}"#))

    // A dialled number that is in the contacts goes by its name, however it is written.
    try await socket.send(.string(#"{"type":"contacts","first":"1","list":"Meera\t+91 98765 43210\n"}"#))
    try await until { !$0.contacts.isEmpty }
    server.dial("9876543210")
    _ = try await command()
    try await until { $0.call?.name == "Meera" }
    try await socket.send(.string(#"{"type":"call","state":"active"}"#))
    try await socket.send(.string(#"{"type":"call","state":"idle"}"#))
    try await until { $0.recents.first?.name == "Meera" && $0.recents.first?.kind == .outgoing }

    try await socket.send(.string(#"{"type":"call","state":"ringing"}"#))
    try await socket.send(.string(#"{"type":"call","state":"ringing","number":"555"}"#))
    try await socket.send(.string(#"{"type":"call","state":"idle"}"#))
    try await until { $0.recents.first?.number == "555" && $0.recents.first?.kind == .missed }
    #expect(box.state.recents.map(\.number) == ["555", "9876543210", "123"], "failed dials are not listed")

    server.pairNewPhone()
    try await until { !$0.connected }
    #expect(box.state.recents.isEmpty, "the next phone's owner must not see these")
}

/// Bytes of 0xFF are all "/" in base64, which JSON writes as "\/": the longest a piece can get.
@Test(.timeLimit(.minutes(1))) func theLongestPieceFitsThroughTheSocket() async throws {
    let inbox = folder()
    try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
    let box = Box()
    let server = try Server(folder: folder(), downloads: inbox) { box.state = $0 }
    try server.start(advertise: false)
    defer { server.stop() }
    while box.state.port == 0 { try await Task.sleep(for: .milliseconds(20)) }
    let code = try #require(box.state.pairingCode)
    let query = try #require(URLComponents(string: code)?.queryItems)
    let phone = Phone(try Identity.loadOrCreate(in: folder()), pins: try #require(query.first { $0.name == "fp" }?.value))
    let socket = try await open(phone, port: box.state.port, token: try #require(query.first { $0.name == "token" }?.value))

    let data = Data(repeating: 0xFF, count: 32 * 1024)
    let chunk = data.base64EncodedString().replacingOccurrences(of: "/", with: "\\/")
    try await socket.send(.string(#"{"type":"file","id":"1","name":"a.bin","size":"\#(data.count)"}"#))
    try await socket.send(.string(#"{"type":"chunk","id":"1","data":"\#(chunk)"}"#))
    try await socket.send(.string(#"{"type":"file-end","id":"1"}"#))
    while box.state.transfers.first?.state != .finished { try await Task.sleep(for: .milliseconds(20)) }
    #expect(try Data(contentsOf: inbox.appending(path: "a.bin")) == data)
}

@Test(.timeLimit(.minutes(1))) func textFromThePhoneReachesTheClipboard() async throws {
    let box = Box(), copied = OSAllocatedUnfairLock(initialState: [String]())
    let server = try Server(folder: folder(), onClipboard: { text, sensitive in
        copied.withLock { $0.append(sensitive ? "(hidden) \(text)" : text) }
    }) { box.state = $0 }
    try server.start(advertise: false)
    defer { server.stop() }
    while box.state.port == 0 { try await Task.sleep(for: .milliseconds(20)) }
    let code = try #require(box.state.pairingCode)
    let query = try #require(URLComponents(string: code)?.queryItems)
    let phone = Phone(try Identity.loadOrCreate(in: folder()), pins: try #require(query.first { $0.name == "fp" }?.value))
    let socket = try await open(phone, port: box.state.port, token: try #require(query.first { $0.name == "token" }?.value))

    try await socket.send(.string(#"{"type":"clipboard","text":""}"#))  // nothing: keep the Mac's
    try await socket.send(.string(#"{"type":"clipboard","text":"नमस्ते\nhttps://example.com"}"#))
    try await socket.send(.string(#"{"type":"clipboard","text":"hunter2","sensitive":"1"}"#))
    while copied.withLock({ $0.count < 2 }) { try await Task.sleep(for: .milliseconds(20)) }
    #expect(copied.withLock { $0 } == ["नमस्ते\nhttps://example.com", "(hidden) hunter2"])
}

@Test(.timeLimit(.minutes(1))) func notificationsFromThePhoneArrive() async throws {
    let box = Box(), shown = OSAllocatedUnfairLock(initialState: [[String]]())
    let server = try Server(folder: folder(), onNotification: { note in
        shown.withLock { $0.append([note.app, note.title, note.text, note.key, note.canReply ? "reply" : ""]) }
    }) { box.state = $0 }
    try server.start(advertise: false)
    defer { server.stop() }
    while box.state.port == 0 { try await Task.sleep(for: .milliseconds(20)) }
    let code = try #require(box.state.pairingCode)
    let query = try #require(URLComponents(string: code)?.queryItems)
    let phone = Phone(try Identity.loadOrCreate(in: folder()), pins: try #require(query.first { $0.name == "fp" }?.value))
    let socket = try await open(phone, port: box.state.port, token: try #require(query.first { $0.name == "token" }?.value))

    try await socket.send(.string(#"{"type":"notification","app":"Chat","title":"","text":""}"#))  // nothing to show
    try await socket.send(.string(#"{"type":"notification","app":"Chat","title":"Mira","text":"on my way","key":"0|chat|1","reply":"1"}"#))
    while shown.withLock({ $0.isEmpty }) { try await Task.sleep(for: .milliseconds(20)) }
    #expect(shown.withLock { $0 } == [["Chat", "Mira", "on my way", "0|chat|1", "reply"]])

    server.ring(true)
    while !box.state.ringing { try await Task.sleep(for: .milliseconds(20)) }
    var asked = ""
    while !asked.contains(#""ring""#) {
        if case .string(let message) = try await socket.receive() { asked = message }
    }
    try await socket.send(.string(#"{"type":"ring","on":"0"}"#))  // stopped on the phone
    while box.state.ringing { try await Task.sleep(for: .milliseconds(20)) }

    server.reply(to: "0|chat|1", text: "ok")
    server.dismiss("0|chat|1")
    server.sendClipboard("from the Mac")
    var got: [String] = []
    while got.count < 3 {
        guard case .string(let message) = try await socket.receive() else { continue }
        if ["notification-reply", "notification-clear", "clipboard"].contains(where: { message.contains("\"\($0)\"") }) { got.append(message) }
    }
    #expect(got[0].contains("\"ok\"") && got[1].contains("notification-clear") && got[2].contains("from the Mac"))

    try await socket.send(.string(#"{"type":"phone","label":"realme Narzo","battery":"85","charging":"1"}"#))
    while box.state.battery == nil { try await Task.sleep(for: .milliseconds(20)) }
    #expect(box.state.title == "realme Narzo" && box.state.battery == 85 && box.state.charging)
}

@Test(.timeLimit(.minutes(1))) func thePhoneIsToldTheMacsCharge() async throws {
    let box = Box(), level = OSAllocatedUnfairLock(initialState: "80")
    let server = try Server(folder: folder(), power: { ["type": "mac", "battery": level.withLock { $0 }] }) { box.state = $0 }
    try server.start(advertise: false)
    defer { server.stop() }
    while box.state.port == 0 { try await Task.sleep(for: .milliseconds(20)) }
    let code = try #require(box.state.pairingCode)
    let query = try #require(URLComponents(string: code)?.queryItems)
    let phone = Phone(try Identity.loadOrCreate(in: folder()), pins: try #require(query.first { $0.name == "fp" }?.value))
    let socket = try await open(phone, port: box.state.port, token: try #require(query.first { $0.name == "token" }?.value))

    func charge() async throws -> String {
        while true {
            if case .string(let message) = try await socket.receive(), message.contains("battery") { return message }
        }
    }
    #expect(try await charge().contains("80"), "on connecting")
    level.withLock { $0 = "79" }
    #expect(try await charge().contains("79"), "when it changes")
}

@Test(.timeLimit(.minutes(1))) func textMessagesAreGroupedByWhoTheyAreWith() async throws {
    let (server, box) = try await start(folder())
    defer { server.stop() }
    let code = try #require(box.state.pairingCode)
    let query = try #require(URLComponents(string: code)?.queryItems)
    let phone = Phone(try Identity.loadOrCreate(in: folder()), pins: try #require(query.first { $0.name == "fp" }?.value))
    let socket = try await open(phone, port: box.state.port, token: try #require(query.first { $0.name == "token" }?.value))

    func send(_ message: [String: String]) async throws {
        try await socket.send(.string(String(decoding: try JSONEncoder().encode(message), as: UTF8.self)))
    }
    try await send(["type": "sms", "denied": "1"])
    while box.state.textsAllowed == nil { try await Task.sleep(for: .milliseconds(20)) }
    #expect(box.state.textsAllowed == false)

    try await send(["type": "contacts", "first": "1", "list": "Meera\t98765 43210\n"])
    try await send(["type": "sms", "first": "1", "send": "1", "list": #"[{"from":"+919876543210","body":"hi","date":1000,"sent":false},{"from":"VM-BANK","body":"code 42","date":3000,"sent":false}]"#])
    try await send(["type": "sms", "list": #"[{"from":"9876543210","body":"hello","date":2000,"sent":true}]"#])
    while box.state.conversations.map(\.messages.count) != [1, 2] { try await Task.sleep(for: .milliseconds(20)) }
    #expect(box.state.textsAllowed == true)
    #expect(box.state.canText)
    try await send(["type": "phone", "dnd": "1"])
    while !box.state.quiet { try await Task.sleep(for: .milliseconds(20)) }
    #expect(box.state.conversations.map(\.name) == ["", "Meera"])
    #expect(box.state.conversations[1].messages.map(\.body) == ["hi", "hello"])
}

@Test(.timeLimit(.minutes(1))) func picturesOfTheScreenReachTheMac() async throws {
    let box = Box(), got = OSAllocatedUnfairLock(initialState: [Int?]())
    let server = try Server(folder: folder(), power: { nil }, onVideo: { data in got.withLock { $0.append(data?.count) } }) { box.state = $0 }
    try server.start(advertise: false)
    defer { server.stop() }
    while box.state.port == 0 { try await Task.sleep(for: .milliseconds(20)) }
    let code = try #require(box.state.pairingCode)
    let query = try #require(URLComponents(string: code)?.queryItems)
    let phone = Phone(try Identity.loadOrCreate(in: folder()), pins: try #require(query.first { $0.name == "fp" }?.value))
    let socket = try await open(phone, port: box.state.port, token: try #require(query.first { $0.name == "token" }?.value))

    try await socket.send(.data(Data(repeating: 7, count: 300_000)))  // a large whole picture
    try await socket.send(.string(#"{"type":"mirror-end"}"#))
    while got.withLock({ $0.count < 2 }) { try await Task.sleep(for: .milliseconds(20)) }
    #expect(got.withLock { $0 } == [300_000, nil])
}

@Test(.timeLimit(.minutes(1))) func aSecondRingLeavesTheLiveCallAlone() async throws {
    let (server, box) = try await start(folder())
    defer { server.stop() }
    let code = try #require(box.state.pairingCode)
    let query = try #require(URLComponents(string: code)?.queryItems)
    let phone = Phone(try Identity.loadOrCreate(in: folder()), pins: try #require(query.first { $0.name == "fp" }?.value))
    let socket = try await open(phone, port: box.state.port, token: try #require(query.first { $0.name == "token" }?.value))

    func report(_ state: String, _ number: String = "") async throws {
        try await socket.send(.string(#"{"type":"call","state":"\#(state)","number":"\#(number)"}"#))
    }
    func until(_ done: (Server.State) -> Bool) async throws {
        while !done(box.state) { try await Task.sleep(for: .milliseconds(20)) }
    }
    _ = try await socket.receive()  // the request for contacts
    try await report("ringing", "111")
    try await until { $0.call != nil }
    server.answer()
    _ = try await socket.receive()
    try await report("active", "111")
    try await until { $0.call?.answered != nil }
    try await report("ringing", "222")  // call waiting
    try await report("active", "222")   // declined
    try await report("idle")
    try await until { $0.call == nil }
    #expect(box.state.recents.map(\.number) == ["111"])

    // The phone drops off during a call answered here: the next one, answered on the phone, stays there.
    try await report("ringing", "333")
    try await until { $0.call != nil }
    server.answer()
    _ = try await socket.receive()
    socket.cancel(with: .goingAway, reason: nil)
    try await until { !$0.connected }
    let session = URLSession(configuration: .ephemeral, delegate: phone, delegateQueue: nil)
    let again = session.webSocketTask(with: URL(string: "wss://localhost:\(box.state.port)/")!)
    again.resume()
    try await again.send(.string(#"{"type":"hello"}"#))
    try await until { $0.connected }
    try await again.send(.string(#"{"type":"call","state":"ringing"}"#))
    try await until { $0.call != nil }
    try await again.send(.string(#"{"type":"call","state":"active"}"#))
    try await until { $0.call == nil || $0.call?.answered != nil }
    #expect(box.state.call == nil)
}

@Test(.timeLimit(.minutes(1))) func strangersCannotPileUpConnections() async throws {
    let (server, box) = try await start(folder())
    defer { server.stop() }
    let code = try #require(box.state.pairingCode)
    let query = try #require(URLComponents(string: code)?.queryItems)
    let mac = try #require(query.first { $0.name == "fp" }?.value)
    let token = try #require(query.first { $0.name == "token" }?.value)
    let phone = Phone(try Identity.loadOrCreate(in: folder()), pins: mac)

    // Eight that finish the TLS handshake and then never say hello.
    let session = URLSession(configuration: .ephemeral, delegate: phone, delegateQueue: nil)
    var idle: [URLSessionWebSocketTask] = []
    for _ in 0..<8 {
        let socket = session.webSocketTask(with: URL(string: "wss://localhost:\(box.state.port)/")!)
        socket.resume()
        idle.append(socket)
    }
    try await Task.sleep(for: .seconds(1))  // their handshakes
    #expect(await phone.connects(port: box.state.port, token: token) == false)
    idle.forEach { $0.cancel(with: .goingAway, reason: nil) }
    try await Task.sleep(for: .milliseconds(500))
    #expect(await phone.connects(port: box.state.port, token: token))
}
