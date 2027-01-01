// An accent the owner picked, made readable on the page it is drawn on. Palette.kt does the same on the phone.
import Foundation

public enum Tint {
    /// `color`, moved towards white or black only as far as it takes to read on `ground` (WCAG 4.5:1).
    public static func legible(_ color: Int, on ground: Int) -> Int {
        let end = luminance(ground) < 0.2 ? 0xFFFFFF : 0x000000
        var step = 0.0, result = color
        while contrast(result, ground) < 4.5, step < 1 {
            step += 0.05
            result = mix(color, end, step)
        }
        return result
    }

    /// Text to put on a fill of `color`.
    public static func ink(on color: Int) -> Int {
        let dark = mix(color, 0x000000, 0.8)
        return contrast(dark, color) >= 4.5 ? dark : 0xFFFFFF
    }

    static func mix(_ a: Int, _ b: Int, _ share: Double) -> Int {
        [16, 8, 0].reduce(0) { result, shift in
            let from = Double(a >> shift & 0xFF), to = Double(b >> shift & 0xFF)
            return result | Int((from + (to - from) * min(share, 1)).rounded()) << shift
        }
    }

    public static func contrast(_ a: Int, _ b: Int) -> Double {
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    private static func luminance(_ color: Int) -> Double {
        let parts = [16, 8, 0].map { shift in
            let v = Double(color >> shift & 0xFF) / 255
            return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
    }
}
