// The phone's text messages, grouped by who they are with. Held in memory only.
import Foundation

extension Server {
    public struct Sms: Sendable, Hashable, Decodable {
        public var from: String, body: String
        public var date: Double  // milliseconds since 1970, as Android keeps it
        public var sent: Bool
        public var time: Date { Date(timeIntervalSince1970: date / 1000) }
    }

    public struct Conversation: Sendable, Identifiable {
        public var id: String, number: String, name: String
        public var messages: [Sms]  // oldest first
        public init(id: String, number: String, name: String, messages: [Sms]) {
            self.id = id; self.number = number; self.name = name; self.messages = messages
        }
    }

    /// Latest conversation first. A sender such as "VM-HDFCBK" is not a number and keeps its own thread.
    static func conversations(_ messages: [Sms], name: (String) -> String) -> [Conversation] {
        Dictionary(grouping: messages) { sms in
            sms.from.contains(where: \.isLetter) ? sms.from : numberKey(sms.from)
        }
        .map { key, all in
            let all = all.sorted { $0.date < $1.date }
            let number = all[all.count - 1].from
            return Conversation(id: key, number: number,
                                name: number.contains(where: \.isLetter) ? "" : name(number), messages: all)
        }
        .sorted { $0.messages[$0.messages.count - 1].date > $1.messages[$1.messages.count - 1].date }
    }
}
