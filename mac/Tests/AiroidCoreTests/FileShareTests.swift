import Foundation
import Testing
@testable import AiroidCore

@Test func namesCannotLeaveTheFolder() {
    #expect(safeName("../../.ssh/authorized_keys") == "authorized_keys")
    #expect(safeName("..") == "file")
    #expect(safeName(".hidden") == "hidden")
    #expect(safeName("a\nb:c.txt") == "abc.txt")
    #expect(safeName(String(repeating: "é", count: 300) + ".jpg").utf8.count <= 205)
}

/// Two shares wired to each other stand in for the Mac and the phone.
private final class Pair: @unchecked Sendable {
    let queue = DispatchQueue(label: "test.files")
    var from: FileShare!, to: FileShare!
    let inbox = FileManager.default.temporaryDirectory.appending(path: "airoid-files-\(UUID().uuidString)")

    init() throws {
        try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        from = FileShare(folder: inbox, queue: queue, send: { [unowned self] message, done in
            queue.async { self.to.handle(message); done?(true) }
            return true
        }, changed: {})
        to = FileShare(folder: inbox, queue: queue, send: { [unowned self] message, done in
            queue.async { self.from.handle(message); done?(true) }
            return true
        }, changed: {})
    }

    func wait(_ done: @escaping (Pair) -> Bool) async throws {
        while !queue.sync(execute: { done(self) }) { try await Task.sleep(for: .milliseconds(10)) }
    }
}

@Test(.timeLimit(.minutes(1))) func aFileArrivesWholeAndNothingIsOverwritten() async throws {
    let pair = try Pair()
    let source = FileManager.default.temporaryDirectory.appending(path: "airoid-\(UUID().uuidString).bin")
    let data = Data((0..<100_000).map { UInt8(truncatingIfNeeded: $0 * 7) })
    try data.write(to: source)

    pair.queue.sync { pair.from.send([source, source]) }
    try await pair.wait { $0.from.transfers.allSatisfy { $0.state == .finished } }
    let saved = pair.queue.sync { pair.to.transfers.compactMap(\.url) }
    #expect(Set(saved).count == 2)
    for url in saved { #expect(try Data(contentsOf: url) == data) }
}

@Test(.timeLimit(.minutes(1))) func aBrokenTransferLeavesNothingBehind() async throws {
    let pair = try Pair()
    pair.queue.sync {
        pair.to.handle(["type": "file", "id": "1", "name": "x", "size": "3"])
        pair.to.handle(["type": "chunk", "id": "1", "data": Data("toolong".utf8).base64EncodedString()])
        pair.to.handle(["type": "file", "id": "2", "name": "y", "size": "9"])
        pair.to.handle(["type": "chunk", "id": "2", "data": Data("abc".utf8).base64EncodedString()])
        pair.to.disconnected()
    }
    #expect(pair.queue.sync { pair.to.transfers.map(\.state) } == [.failed, .failed])
    #expect(try FileManager.default.contentsOfDirectory(atPath: pair.inbox.path).isEmpty)
}
