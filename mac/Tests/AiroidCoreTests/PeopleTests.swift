import Foundation
import Testing
@testable import AiroidCore

@Test func aPersonIsListedOnce() {
    let people = Server.people([("Priya", "+91 98765 43210"), ("priya ", "98765-43210"), ("Priya", "(987) 654 3210"),
                                ("Priya", "040 1234"), ("Ravi", "555")])
    #expect(people.map(\.name) == ["Priya", "Ravi"])
    #expect(people.first?.numbers == ["+91 98765 43210", "040 1234"])
}

// As a phone's call log does: back-to-back calls with one number on one day are one row.
@Test func callsInARowAreOneRow() {
    let noon = Calendar.current.startOfDay(for: Date()).addingTimeInterval(12 * 3600)
    func call(_ number: String, daysAgo: Int = 0) -> Server.Recent {
        var recent = Server.Recent(name: "", number: number, kind: .missed)
        recent.date = noon.addingTimeInterval(Double(-daysAgo) * 86_400)
        return recent
    }
    let calls = [call("+91 98765 43210"), call("9876543210"), call("555"), call("9876543210"),
                 call("9876543210", daysAgo: 1), call("", daysAgo: 1), call("", daysAgo: 1)]
    let rows = Server.grouped(calls)
    #expect(rows.map(\.count) == [2, 1, 1, 1, 1, 1])
    #expect(rows.first?.latest.id == calls[0].id)
}
