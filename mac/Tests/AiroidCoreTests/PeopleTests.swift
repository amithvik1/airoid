import Testing
@testable import AiroidCore

@Test func aPersonIsListedOnce() {
    let people = Server.people([("Priya", "+91 98765 43210"), ("priya ", "98765-43210"), ("Priya", "(987) 654 3210"),
                                ("Priya", "040 1234"), ("Ravi", "555")])
    #expect(people.map(\.name) == ["Priya", "Ravi"])
    #expect(people.first?.numbers == ["+91 98765 43210", "040 1234"])
}
