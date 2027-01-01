// Files between the Mac and the phone, in pieces over the paired connection.
//
//   sender:   file {id, name, size}, chunk {id, data: base64}…, file-end {id}
//   receiver: file-done {id} once saved, or file-failed {id}
import Foundation

extension Server {
    public struct Transfer: Sendable, Equatable, Identifiable {
        public enum State: String, Sendable { case waiting, moving, finished, failed }
        public let id: String
        public var name: String
        public var size: Int64
        public var done: Int64 = 0
        public var incoming: Bool
        public var state = State.waiting
        public var url: URL?  // the file on this Mac
        public init(id: String, name: String, size: Int64, incoming: Bool) {
            self.id = id; self.name = name; self.size = size; self.incoming = incoming
        }
    }
}

/// A name that stays inside the folder it is saved to, and is short enough to save.
func safeName(_ name: String) -> String {
    var clean = String(name.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last ?? "")
        .filter { !$0.isNewline && $0 != ":" && $0.unicodeScalars.allSatisfy { $0.value >= 32 } }
    clean = String(clean.drop { $0 == "." || $0 == " " })  // no hidden files, no ".."
    var ending = (clean as NSString).pathExtension
    var stem = (clean as NSString).deletingPathExtension
    if ending.utf8.count > 20 { stem = clean; ending = "" }
    while stem.utf8.count > 200 { stem.removeLast() }
    if stem.isEmpty { return "file" }
    return ending.isEmpty ? stem : "\(stem).\(ending)"
}

/// Used only on the server's queue.
final class FileShare: @unchecked Sendable {  // all state lives on the server's queue
    typealias Send = (_ message: [String: String], _ done: (@Sendable (Bool) -> Void)?) -> Bool

    static let piece = 32 * 1024  // 44 KB as base64, up to 88 KB once JSON escapes its slashes
    private static let largest: Int64 = 8 << 30

    private(set) var transfers: [Server.Transfer] = []  // newest first
    private let folder: URL  // where received files land
    private let queue: DispatchQueue
    private let send: Send
    private let changed: () -> Void
    private var outbox: [(id: String, url: URL)] = []
    private var clips: Set<String> = []  // ids of pictures that are for the clipboard, either way
    private let clipped: (URL) -> Void
    private var sending: (id: String, handle: FileHandle)?
    private var receiving: [String: (handle: FileHandle, part: URL)] = [:]

    init(folder: URL, queue: DispatchQueue, send: @escaping Send, changed: @escaping () -> Void,
         clipped: @escaping (URL) -> Void = { _ in }) {
        self.clipped = clipped
        self.folder = folder
        self.queue = queue
        self.send = send
        self.changed = changed
    }

    func send(_ files: [URL], clip: Bool = false) {
        for url in files {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            let regular = values?.isRegularFile == true
            var transfer = Server.Transfer(id: UUID().uuidString, name: url.lastPathComponent,
                                           size: Int64(values?.fileSize ?? 0), incoming: false)
            transfer.url = url
            if !regular || transfer.size > Self.largest { transfer.state = .failed }  // folders, among others
            add(transfer)
            if transfer.state == .waiting { outbox.append((transfer.id, url)) }
            if clip { clips.insert(transfer.id) }
        }
        changed()
        next()
    }

    func clear() {
        transfers.removeAll { $0.state == .finished || $0.state == .failed }
        changed()
    }

    /// The phone is gone: nothing half-done can finish.
    func disconnected() {
        for transfer in transfers where transfer.state == .waiting || transfer.state == .moving { fail(transfer.id) }
    }

    func handle(_ message: [String: String]) {
        guard let id = message["id"], !id.isEmpty else { return }
        switch message["type"] {
        case "file": begin(id, message)
        case "chunk": take(id, message["data"] ?? "")
        case "file-end": finish(id)
        case "file-done": update(id) { if !$0.incoming { $0.state = .finished; $0.done = $0.size } }; changed()
        case "file-failed": fail(id); next()
        default: break
        }
    }

    // MARK: Sending

    private func next() {
        guard sending == nil, !outbox.isEmpty else { return }
        let (id, url) = outbox.removeFirst()
        guard let transfer = transfers.first(where: { $0.id == id }), let handle = try? FileHandle(forReadingFrom: url),
              send(["type": "file", "id": id, "name": transfer.name, "size": String(transfer.size),
                    "clip": clips.contains(id) ? "1" : "0"], nil)
        else {
            fail(id)
            return next()
        }
        sending = (id, handle)
        update(id) { $0.state = .moving }
        changed()
        pump()
    }

    /// One piece, then the next once that one has left, so call messages get through in between.
    private func pump() {
        guard let (id, handle) = sending else { return }
        let data: Data
        do { data = try handle.read(upToCount: Self.piece) ?? Data() } catch { return give(up: id) }
        if data.isEmpty {
            // Shorter than announced: the file changed under us.
            guard let transfer = transfers.first(where: { $0.id == id }), transfer.done == transfer.size,
                  send(["type": "file-end", "id": id], nil) else { return give(up: id) }
            try? handle.close()
            sending = nil
            return next()
        }
        let sent = send(["type": "chunk", "id": id, "data": data.base64EncodedString()]) { [weak self, queue] ok in
            queue.async {
                guard let self, self.sending?.id == id else { return }
                if !ok { return self.give(up: id) }
                self.progress(id, data.count)
                self.pump()
            }
        }
        if !sent { give(up: id) }
    }

    private func give(up id: String) {
        _ = send(["type": "file-failed", "id": id], nil)
        fail(id)
        next()
    }

    // MARK: Receiving

    private func begin(_ id: String, _ message: [String: String]) {
        guard receiving[id] == nil, !transfers.contains(where: { $0.id == id }), receiving.count < 4,
              let size = message["size"].flatMap(Int64.init), size >= 0, size <= Self.largest else {
            _ = send(["type": "file-failed", "id": id], nil)
            return
        }
        let part = folder.appending(path: ".airoid-\(UUID().uuidString).part")
        var transfer = Server.Transfer(id: id, name: safeName(message["name"] ?? ""), size: size, incoming: true)
        transfer.state = .moving
        add(transfer)
        guard FileManager.default.createFile(atPath: part.path, contents: nil),
              let handle = try? FileHandle(forWritingTo: part) else { return reject(id) }
        receiving[id] = (handle, part)
        if message["clip"] == "1" { clips.insert(id) }
        changed()
    }

    private func take(_ id: String, _ text: String) {
        guard let open = receiving[id], let data = Data(base64Encoded: text),
              let transfer = transfers.first(where: { $0.id == id }) else { return }
        // More than announced is not the file that was offered.
        guard transfer.done + Int64(data.count) <= transfer.size, (try? open.handle.write(contentsOf: data)) != nil
        else { return reject(id) }
        progress(id, data.count)
    }

    private func finish(_ id: String) {
        guard let open = receiving[id], let transfer = transfers.first(where: { $0.id == id }) else { return }
        guard transfer.done == transfer.size, (try? open.handle.close()) != nil else { return reject(id) }
        // A picture for the clipboard does not belong in Downloads.
        var destination = clips.contains(id)
            ? FileManager.default.temporaryDirectory.appending(path: "clip-\(UUID().uuidString)-\(transfer.name)")
            : unused(transfer.name)
        guard (try? FileManager.default.moveItem(at: open.part, to: destination)) != nil else { return reject(id) }
        // Marked as downloaded, so macOS checks a received app before running it.
        var values = URLResourceValues()
        values.quarantineProperties = [kLSQuarantineAgentNameKey as String: "Airoid"]
        try? destination.setResourceValues(values)
        receiving[id] = nil
        update(id) { $0.state = .finished; $0.url = destination; $0.name = destination.lastPathComponent }
        _ = send(["type": "file-done", "id": id], nil)
        if clips.contains(id) { clipped(destination) }
        changed()
    }

    /// `name`, or "name 2", "name 3"… if something is there already.
    private func unused(_ name: String) -> URL {
        let stem = (name as NSString).deletingPathExtension, ending = (name as NSString).pathExtension
        var url = folder.appending(path: name), count = 1
        while FileManager.default.fileExists(atPath: url.path) {
            count += 1
            url = folder.appending(path: ending.isEmpty ? "\(stem) \(count)" : "\(stem) \(count).\(ending)")
        }
        return url
    }

    private func reject(_ id: String) {
        _ = send(["type": "file-failed", "id": id], nil)
        fail(id)
    }

    // MARK: Both ways

    private func add(_ transfer: Server.Transfer) {
        transfers.insert(transfer, at: 0)
        // Forget old finished ones; never one still going.
        while transfers.count > 50, let old = transfers.lastIndex(where: { $0.state == .finished || $0.state == .failed }) {
            transfers.remove(at: old)
        }
    }

    private func update(_ id: String, _ change: (inout Server.Transfer) -> Void) {
        if let index = transfers.firstIndex(where: { $0.id == id }) { change(&transfers[index]) }
    }

    /// Tells the screen once a percent, not once a piece.
    private func progress(_ id: String, _ bytes: Int) {
        guard let index = transfers.firstIndex(where: { $0.id == id }) else { return }
        let before = transfers[index].done * 100 / max(transfers[index].size, 1)
        transfers[index].done += Int64(bytes)
        if transfers[index].done * 100 / max(transfers[index].size, 1) != before { changed() }
    }

    private func fail(_ id: String) {
        outbox.removeAll { $0.id == id }
        if sending?.id == id { try? sending?.handle.close(); sending = nil }
        if let open = receiving.removeValue(forKey: id) {
            try? open.handle.close()
            try? FileManager.default.removeItem(at: open.part)
        }
        update(id) { if $0.state != .finished { $0.state = .failed } }
        changed()
    }
}
