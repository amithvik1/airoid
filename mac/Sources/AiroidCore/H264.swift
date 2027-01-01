import Foundation

/// The units of an H.264 stream that marks them with start codes (00 00 01), without the marks.
public func nalUnits(_ data: Data) -> [Data] {
    let bytes = [UInt8](data)
    var marks: [(at: Int, after: Int)] = [], i = 0
    while i + 2 < bytes.count {
        if bytes[i] == 0, bytes[i + 1] == 0, bytes[i + 2] == 1 {
            marks.append((i > 0 && bytes[i - 1] == 0 ? i - 1 : i, i + 3))
            i += 3
        } else {
            i += 1
        }
    }
    return marks.indices.map { k in Data(bytes[marks[k].after..<(k + 1 < marks.count ? marks[k + 1].at : bytes.count)]) }
}
