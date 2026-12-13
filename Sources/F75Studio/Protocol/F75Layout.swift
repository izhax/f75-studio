import Foundation

/// One physical key on the ANSI F75. Geometry is in points on a 648 x 250 board.
struct PhysicalKey: Identifiable, Hashable {
    let label: String
    let usage: UInt16?      // factory HID usage, nil for Fn
    let x: Double
    let y: Double
    let w: Double
    let h: Double

    var id: String { usage.map { "u\($0)" } ?? "fn" }
    var isFn: Bool { usage == nil }
    var matrix: Int? {
        guard let usage else { return F75.fnMatrixIndex }
        return matrixIndex(forUsage: usage)
    }
    var isProtected: Bool { matrix.map { F75.protectedSourceIndices.contains($0) } ?? true }
}

enum F75Layout {
    static let width = 648.0
    static let height = 250.0

    static let keys: [PhysicalKey] = {
        let rows: [(String, UInt16?, Double, Double, Double)] = [
            ("Esc", 41, 0, 0, 38),
            ("F1", 58, 60, 0, 38), ("F2", 59, 100, 0, 38), ("F3", 60, 140, 0, 38), ("F4", 61, 180, 0, 38),
            ("F5", 62, 230, 0, 38), ("F6", 63, 270, 0, 38), ("F7", 64, 310, 0, 38), ("F8", 65, 350, 0, 38),
            ("F9", 66, 400, 0, 38), ("F10", 67, 440, 0, 38), ("F11", 68, 480, 0, 38), ("F12", 69, 520, 0, 38),

            ("`", 53, 0, 52, 38), ("1", 30, 40, 52, 38), ("2", 31, 80, 52, 38), ("3", 32, 120, 52, 38),
            ("4", 33, 160, 52, 38), ("5", 34, 200, 52, 38), ("6", 35, 240, 52, 38), ("7", 36, 280, 52, 38),
            ("8", 37, 320, 52, 38), ("9", 38, 360, 52, 38), ("0", 39, 400, 52, 38), ("-", 45, 440, 52, 38),
            ("=", 46, 480, 52, 38), ("Backspace", 42, 520, 52, 78), ("Del", 76, 610, 52, 38),

            ("Tab", 43, 0, 92, 58), ("Q", 20, 60, 92, 38), ("W", 26, 100, 92, 38), ("E", 8, 140, 92, 38),
            ("R", 21, 180, 92, 38), ("T", 23, 220, 92, 38), ("Y", 28, 260, 92, 38), ("U", 24, 300, 92, 38),
            ("I", 12, 340, 92, 38), ("O", 18, 380, 92, 38), ("P", 19, 420, 92, 38), ("[", 47, 460, 92, 38),
            ("]", 48, 500, 92, 38), ("\\", 49, 540, 92, 58), ("PgUp", 75, 610, 92, 38),

            ("Caps", 57, 0, 132, 68), ("A", 4, 70, 132, 38), ("S", 22, 110, 132, 38), ("D", 7, 150, 132, 38),
            ("F", 9, 190, 132, 38), ("G", 10, 230, 132, 38), ("H", 11, 270, 132, 38), ("J", 13, 310, 132, 38),
            ("K", 14, 350, 132, 38), ("L", 15, 390, 132, 38), (";", 51, 430, 132, 38), ("'", 52, 470, 132, 38),
            ("Enter", 40, 510, 132, 88), ("PgDn", 78, 610, 132, 38),

            ("Shift", 225, 0, 172, 88), ("Z", 29, 90, 172, 38), ("X", 27, 130, 172, 38), ("C", 6, 170, 172, 38),
            ("V", 25, 210, 172, 38), ("B", 5, 250, 172, 38), ("N", 17, 290, 172, 38), ("M", 16, 330, 172, 38),
            (",", 54, 370, 172, 38), (".", 55, 410, 172, 38), ("/", 56, 450, 172, 38), ("Shift", 229, 490, 172, 68),
            ("↑", 82, 570, 172, 38), ("End", 77, 610, 172, 38),

            ("Ctrl", 224, 0, 212, 48), ("Win", 227, 50, 212, 48), ("Alt", 226, 100, 212, 48),
            ("Space", 44, 150, 212, 248), ("Fn", nil, 400, 212, 48), ("Ctrl", 228, 450, 212, 48),
            ("←", 80, 530, 212, 38), ("↓", 81, 570, 212, 38), ("→", 79, 610, 212, 38),
        ]
        return rows.map { PhysicalKey(label: $0.0, usage: $0.1, x: $0.2, y: $0.3, w: $0.4, h: 38) }
    }()

    static func key(forUsage usage: UInt16) -> PhysicalKey? {
        keys.first { $0.usage == usage }
    }
}

/// A key the user can pick as a remap target. macKeyCode is the macOS virtual key code.
struct CatalogKey: Identifiable, Hashable {
    let name: String
    let usage: UInt16
    let macKeyCode: UInt16?
    let group: String
    var id: UInt16 { usage }
}

enum KeyCatalog {
    static let all: [CatalogKey] = {
        var list: [CatalogKey] = []
        let letters: [(String, UInt16)] = [
            ("A", 0x00), ("B", 0x0B), ("C", 0x08), ("D", 0x02), ("E", 0x0E), ("F", 0x03), ("G", 0x05),
            ("H", 0x04), ("I", 0x22), ("J", 0x26), ("K", 0x28), ("L", 0x25), ("M", 0x2E), ("N", 0x2D),
            ("O", 0x1F), ("P", 0x23), ("Q", 0x0C), ("R", 0x0F), ("S", 0x01), ("T", 0x11), ("U", 0x20),
            ("V", 0x09), ("W", 0x0D), ("X", 0x07), ("Y", 0x10), ("Z", 0x06),
        ]
        for (i, l) in letters.enumerated() {
            list.append(CatalogKey(name: l.0, usage: UInt16(4 + i), macKeyCode: l.1, group: "Letters"))
        }
        let digits: [UInt16] = [0x12, 0x13, 0x14, 0x15, 0x17, 0x16, 0x1A, 0x1C, 0x19, 0x1D]
        for i in 0..<10 {
            let name = i == 9 ? "0" : "\(i + 1)"
            list.append(CatalogKey(name: name, usage: UInt16(30 + i), macKeyCode: digits[i], group: "Numbers"))
        }
        let other: [(String, UInt16, UInt16?, String)] = [
            ("Enter", 40, 0x24, "Editing"), ("Esc", 41, 0x35, "Editing"), ("Backspace", 42, 0x33, "Editing"),
            ("Tab", 43, 0x30, "Editing"), ("Space", 44, 0x31, "Editing"), ("Caps Lock", 57, 0x39, "Editing"),
            ("Delete", 76, 0x75, "Editing"), ("Insert / Help", 73, 0x72, "Editing"),
            ("-", 45, 0x1B, "Symbols"), ("=", 46, 0x18, "Symbols"), ("[", 47, 0x21, "Symbols"),
            ("]", 48, 0x1E, "Symbols"), ("\\", 49, 0x2A, "Symbols"), (";", 51, 0x29, "Symbols"),
            ("'", 52, 0x27, "Symbols"), ("`", 53, 0x32, "Symbols"), (",", 54, 0x2B, "Symbols"),
            (".", 55, 0x2F, "Symbols"), ("/", 56, 0x2C, "Symbols"),
            ("Home", 74, 0x73, "Navigation"), ("End", 77, 0x77, "Navigation"), ("Page Up", 75, 0x74, "Navigation"),
            ("Page Down", 78, 0x79, "Navigation"), ("Right", 79, 0x7C, "Navigation"), ("Left", 80, 0x7B, "Navigation"),
            ("Down", 81, 0x7D, "Navigation"), ("Up", 82, 0x7E, "Navigation"),
            ("F1", 58, 0x7A, "Function"), ("F2", 59, 0x78, "Function"), ("F3", 60, 0x63, "Function"),
            ("F4", 61, 0x76, "Function"), ("F5", 62, 0x60, "Function"), ("F6", 63, 0x61, "Function"),
            ("F7", 64, 0x62, "Function"), ("F8", 65, 0x64, "Function"), ("F9", 66, 0x65, "Function"),
            ("F10", 67, 0x6D, "Function"), ("F11", 68, 0x67, "Function"), ("F12", 69, 0x6F, "Function"),
            ("F13", 104, 0x69, "Function"), ("F14", 105, 0x6B, "Function"), ("F15", 106, 0x71, "Function"),
            ("F16", 107, 0x6A, "Function"), ("F17", 108, 0x40, "Function"), ("F18", 109, 0x4F, "Function"),
            ("F19", 110, 0x50, "Function"), ("F20", 111, 0x5A, "Function"),
            ("Left Control", 224, 0x3B, "Modifiers"), ("Left Shift", 225, 0x38, "Modifiers"),
            ("Left Option", 226, 0x3A, "Modifiers"), ("Left Command", 227, 0x37, "Modifiers"),
            ("Right Control", 228, 0x3E, "Modifiers"), ("Right Shift", 229, 0x3C, "Modifiers"),
            ("Right Option", 230, 0x3D, "Modifiers"), ("Right Command", 231, 0x36, "Modifiers"),
        ]
        for o in other {
            list.append(CatalogKey(name: o.0, usage: o.1, macKeyCode: o.2, group: o.3))
        }
        return list
    }()

    static let groups = ["Letters", "Numbers", "Editing", "Symbols", "Navigation", "Function", "Modifiers"]

    static func name(forUsage u: UInt16) -> String {
        all.first { $0.usage == u }?.name ?? String(format: "Key 0x%02X", u)
    }

    static func macKeyCode(forUsage u: UInt16) -> UInt16? {
        all.first { $0.usage == u }?.macKeyCode
    }

    static func usage(forMacKeyCode code: UInt16) -> UInt16? {
        all.first { $0.macKeyCode == code }?.usage
    }

    static func name(forMacKeyCode code: UInt16) -> String {
        all.first { $0.macKeyCode == code }?.name ?? "Key \(code)"
    }

    /// F13 to F20: spare keys the app uses as private triggers for F75 key actions.
    /// Keypad keys follow, since the F75 has no keypad. They only clash if you also use a separate numpad.
    static let triggerSlots: [(usage: UInt16, macKeyCode: UInt16)] = [
        (104, 0x69), (105, 0x6B), (106, 0x71), (107, 0x6A), (108, 0x40), (109, 0x4F), (110, 0x50), (111, 0x5A),
        (0x59, 0x53), (0x5A, 0x54), (0x5B, 0x55), (0x5C, 0x56), (0x5D, 0x57),
        (0x5E, 0x58), (0x5F, 0x59), (0x60, 0x5B), (0x61, 0x5C), (0x62, 0x52),
    ]

    static let modifierMacKeyCodes: Set<UInt16> = [0x37, 0x36, 0x38, 0x3C, 0x3A, 0x3D, 0x3B, 0x3E, 0x3F]
}
