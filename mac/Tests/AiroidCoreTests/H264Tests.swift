import Foundation
import Testing
@testable import AiroidCore

@Test func streamIsCutAtItsStartCodes() {
    let stream = Data([0, 0, 0, 1, 0x67, 1, 0, 0, 1, 0x68, 2, 0, 0, 0, 1, 0x65, 0, 0, 3])
    #expect(nalUnits(stream) == [Data([0x67, 1]), Data([0x68, 2]), Data([0x65, 0, 0, 3])])
    #expect(nalUnits(Data([1, 2])) == [])
}
