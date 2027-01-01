// Contacts as one row a person, and the calls this Mac has seen.
import Foundation

extension Server {
    public struct Contact: Sendable, Hashable {
        public var name: String
        public var numbers: [String]
        public init(name: String, numbers: [String]) { self.name = name; self.numbers = numbers }
    }

    public struct Recent: Sendable, Hashable, Codable, Identifiable {
        public enum Kind: String, Sendable, Codable { case incoming, outgoing, missed }
        public var id = UUID()
        public var name: String
        public var number: String
        public var date = Date()
        public var kind: Kind
        public init(name: String, number: String, kind: Kind) {
            self.name = name; self.number = number; self.kind = kind
        }
    }

    /// The same phone, however it is written: with or without the country code, spaces or brackets.
    // shortcut: compares the last 10 digits, so numbers that differ only in country code count as one.
    public static func numberKey(_ number: String) -> String {
        let digits = number.filter { $0.isNumber || $0 == "*" || $0 == "#" }
        return String(digits.suffix(10))
    }

    /// Why `number` cannot be dialled, in words for its owner; nil if it can. The same rules as the
    /// phone's `dialable`, which has the last word.
    public static func numberProblem(_ number: String) -> String? {
        let typed = number.filter { !" -().\u{00a0}".contains($0) }
        if typed.contains(where: \.isLetter) { return "A phone number cannot have letters. Find people by name in Contacts." }
        if !typed.allSatisfy({ "0123456789*#+".contains($0) }) { return "A phone number can only have digits, +, * and #." }
        if typed.dropFirst().contains("+") { return "+ can only be at the start of a number." }
        if !typed.contains(where: { "0123456789".contains($0) }) { return "Enter a number with digits in it." }
        if typed.count > 40 { return "That number is too long." }
        if typed.wholeMatch(of: /[*#]{1,2}(002|004|21|61|62|67)[*#].*/) != nil {
            return "Codes that forward calls can only be dialled on the phone."
        }
        return nil
    }

    /// Back-to-back calls with one number on one day, as one row: the latest, and how many.
    public static func grouped(_ recents: [Recent]) -> [(latest: Recent, count: Int)] {
        var rows: [(latest: Recent, count: Int)] = []
        for recent in recents {
            if let last = rows.last?.latest, !numberKey(recent.number).isEmpty,
               numberKey(last.number) == numberKey(recent.number),
               Calendar.current.isDate(last.date, inSameDayAs: recent.date) {
                rows[rows.count - 1].count += 1
            } else {
                rows.append((recent, 1))
            }
        }
        return rows
    }

    /// One entry a name, holding each of its numbers once, in the order first seen.
    static func people(_ rows: [(name: String, number: String)]) -> [Contact] {
        var people: [Contact] = [], at: [String: Int] = [:], seen: Set<String> = []
        for row in rows {
            let name = row.name.trimmingCharacters(in: .whitespaces)
            let person = name.lowercased()
            guard !name.isEmpty, seen.insert(person + "\t" + numberKey(row.number)).inserted else { continue }
            if let index = at[person] {
                people[index].numbers.append(row.number)
            } else {
                at[person] = people.count
                people.append(Contact(name: name, numbers: [row.number]))
            }
        }
        return people
    }
}
