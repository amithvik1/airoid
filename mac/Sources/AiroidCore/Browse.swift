// What the Photos and Phone files add-ons show, as the phone reports it, and the Mac's clipboard history.
import Foundation

extension Server {
    public struct Photo: Sendable, Identifiable, Decodable {
        public var id: String, name: String
        public var thumb: Data?  // JPEG
    }

    public struct Entry: Sendable, Hashable, Decodable {
        public var name: String
        public var dir: Bool
        public var size: Int64
    }

    /// What is playing on the phone.
    public struct Media: Sendable, Equatable {
        public var title: String, artist: String
        public var playing: Bool
        public var art: Data?  // JPEG

        /// nil when nothing is playing or paused there.
        init?(_ message: [String: String]) {
            guard let title = message["title"] else { return nil }
            self.title = String(title.prefix(200))
            artist = String((message["artist"] ?? "").prefix(200))
            playing = message["playing"] == "1"
            art = message["art"].flatMap { Data(base64Encoded: $0) }
        }
    }

    public struct Browse: Sendable {
        public var photos: [Photo] = []  // newest first
        public var photosAllowed: Bool?  // nil until the phone has answered
        public var morePhotos = false
        public var folder = ""           // from the top of the phone's storage
        public var entries: [Entry] = []
        public var filesAllowed: Bool?

        mutating func take(photos message: [String: String]) {
            photosAllowed = message["denied"] == nil
            if message["first"] != nil || message["denied"] != nil { photos = [] }
            photos += Self.list(message).prefix(max(0, 2000 - photos.count)) as ArraySlice<Photo>
            morePhotos = message["more"] == "1"
        }

        mutating func take(folder message: [String: String]) {
            filesAllowed = message["denied"] == nil
            folder = message["path"] ?? ""
            entries = Self.list(message)
        }

        private static func list<T: Decodable>(_ message: [String: String]) -> [T] {
            (try? JSONDecoder().decode([T].self, from: Data((message["list"] ?? "[]").utf8))) ?? []
        }
    }

    /// `text` first, once, keeping every pinned one and the latest 50 others.
    public static func history(_ clips: [Clip], adding text: String) -> [Clip] {
        let pinned = clips.first { $0.text == text }?.pinned ?? false
        var others = 0
        return ([Clip(text: text, pinned: pinned)] + clips.filter { $0.text != text }).filter { clip in
            if clip.pinned { return true }
            others += 1
            return others <= 50
        }
    }

    public struct Clip: Sendable, Hashable {
        public var text: String
        public var pinned: Bool
        public init(text: String, pinned: Bool) { self.text = text; self.pinned = pinned }
    }
}
