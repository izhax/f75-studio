import Foundation

/// Converts between colors as picked on screen and the raw values the F75's RGB LEDs need.
///
/// Screen colors are sRGB, which is gamma encoded, and a display is white balanced.
/// The keyboard drives its LEDs linearly, and its blue LEDs are much stronger than red,
/// so sending screen values straight through makes pale colors (cream, beige, warm white)
/// come out as cool bluish white. This decodes the gamma and applies per-channel gains.
/// The gains are a starting point; "Warmth" lets the user tune them by eye.
enum LEDColor {
    static let enabledKey = "ledColorCorrection"
    static let warmthKey = "ledWarmth"

    static var enabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    /// 0 = coolest (least correction), 1 = warmest. Default 0.5.
    static var warmth: Double {
        let v = UserDefaults.standard.object(forKey: warmthKey) as? Double ?? 0.5
        return min(1, max(0, v))
    }

    private static var gains: (r: Double, g: Double, b: Double) {
        let t = warmth
        return (1.0, 0.90 - 0.25 * t, 0.85 - 0.50 * t)
    }

    private static func decode(_ v: UInt8) -> Double {
        let c = Double(v) / 255
        return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    private static func encode(_ l: Double) -> UInt8 {
        let l = min(1, max(0, l))
        let c = l <= 0.0031308 ? l * 12.92 : 1.055 * pow(l, 1 / 2.4) - 0.055
        return UInt8((c * 255).rounded())
    }

    private static func byte(_ x: Double) -> UInt8 { UInt8((min(1, max(0, x)) * 255).rounded()) }

    /// Screen color to the raw value written to the keyboard.
    static func toDevice(_ c: RGB) -> RGB {
        guard enabled else { return c }
        let g = gains
        return RGB(r: byte(decode(c.r) * g.r), g: byte(decode(c.g) * g.g), b: byte(decode(c.b) * g.b))
    }

    /// Raw keyboard value to the screen color it should look like.
    static func toScreen(_ c: RGB) -> RGB {
        guard enabled else { return c }
        let g = gains
        return RGB(r: encode(Double(c.r) / 255 / g.r), g: encode(Double(c.g) / 255 / g.g), b: encode(Double(c.b) / 255 / g.b))
    }

    /// Like `toDevice`, but keeps the keyboard's current raw value when it already shows
    /// this screen color. Converting back and forth can round by one step, and without
    /// this every reload would look like an edit and trigger another write.
    static func toDevice(_ c: RGB, keeping existing: RGB) -> RGB {
        toScreen(existing) == c ? existing : toDevice(c)
    }

    static func perKeyToScreen(_ bank: PerKeyBank) -> PerKeyBank {
        var out = bank
        for i in 0..<PerKeyBank.slots { out.set(toScreen(bank.color(at: i)), at: i) }
        return out
    }

    static func perKeyToDevice(_ bank: PerKeyBank, keeping existing: PerKeyBank) -> PerKeyBank {
        var out = bank
        for i in 0..<PerKeyBank.slots { out.set(toDevice(bank.color(at: i), keeping: existing.color(at: i)), at: i) }
        return out
    }
}
