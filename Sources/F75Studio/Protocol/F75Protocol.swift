import Foundation

// Wire protocol for the original wired ANSI AULA F75.
// Ported from AULA Studio (MIT): https://github.com/Dahuum/aula-studio
// Reads of every bank are verified on hardware upstream. Writes other than
// brightness are decoded from the official app but not physically confirmed,
// which is why every write here is backed up first and verified by readback.

enum F75 {
    static let wiredVendorID = 0x258A
    static let wiredProductID = 0x010C
    static let receiverVendorID = 0x3554
    static let receiverProductID = 0xFA09
    /// Bluetooth LE ("AULA-F75 5.0 KB"). Confirmed on hardware 2026-12-13. Typing only:
    /// configuration still needs the cable.
    static let bluetoothVendorID = 0x3554
    static let bluetoothProductID = 0xFA07
    static let vendorUsagePage = 0xFF00
    static let reportID: UInt8 = 0x06
    static let reportSize = 520
    static let headerSize = 8
    static let modelIdentity: [UInt8] = [0x03, 0x00, 0x00, 0x00, 0x00, 0xCD]
    static let sleepChoices: [Int] = [0, 60, 90, 120, 180, 240, 300, 600, 900, 1200]
    static let fnMatrixIndex = 53
    /// F1 to F12 and Fn. The firmware uses these as control keys, so they are never remapped.
    static let protectedSourceIndices: Set<Int> = [12, 18, 24, 30, 36, 42, 48, 54, 60, 66, 72, 78, 53]
    static let readDelay: useconds_t = 20_000
    static let writeDelay: useconds_t = 70_000
}

enum F75Error: LocalizedError {
    case notConnected
    case wrongModel(String)
    case length(expected: Int, actual: Int)
    case header(String)
    case signature(String)
    case unsupported(String)
    case io(String)
    case stale
    case verifyFailed(String)
    case layoutMismatch

    var errorDescription: String? {
        switch self {
        case .notConnected:
            return "Keyboard not found. Connect the F75 with the USB cable and set the switch to wired."
        case .wrongModel(let id):
            return "This device reports model identity \(id). Only the original ANSI F75 is supported, so changes are blocked."
        case .length(let e, let a):
            return "Expected \(e) bytes from the keyboard, received \(a)."
        case .header(let what):
            return "Unexpected reply header for \(what)."
        case .signature(let what):
            return "The \(what) data is missing its 5A A5 signature."
        case .unsupported(let msg):
            return msg
        case .io(let msg):
            return "USB error: \(msg)"
        case .stale:
            return "The keyboard changed since it was last read. Reload and try again."
        case .verifyFailed(let what):
            return "Readback after writing did not match for \(what). A backup was saved before the write."
        case .layoutMismatch:
            return "This keyboard's layout does not match the ANSI F75. Key mapping and per-key writes are blocked."
        }
    }
}

func hexString(_ bytes: [UInt8]) -> String {
    bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
}

enum Layer: Int, Codable, CaseIterable, Identifiable {
    case base = 0
    case fn = 1
    var id: Int { rawValue }
    var title: String { self == .base ? "Base layer" : "Fn layer" }
}

enum Packet {
    static func make(command: UInt8, target: UInt8, length: Int) -> [UInt8] {
        var b = [UInt8](repeating: 0, count: F75.reportSize)
        b[0] = F75.reportID
        b[1] = command
        b[2] = target
        b[3] = 0
        b[4] = 1   // total chunks
        b[5] = 0   // chunk index
        b[6] = UInt8(length & 0xFF)
        b[7] = UInt8((length >> 8) & 0xFF)
        return b
    }

    static let identityRequest = make(command: 0x82, target: 1, length: 6)

    static func decodeIdentity(_ reply: [UInt8]) throws -> [UInt8] {
        guard reply.count >= 14 else { throw F75Error.length(expected: 14, actual: reply.count) }
        guard Array(reply[0..<8]) == Array(identityRequest[0..<8]) else { throw F75Error.header("model identity") }
        return Array(reply[8..<14])
    }
}

enum Bank: Hashable {
    case config
    case palette
    case keymap(Layer)
    case perKey

    var name: String {
        switch self {
        case .config: return "configuration"
        case .palette: return "effect colors"
        case .keymap(let l): return l == .base ? "base key map" : "Fn key map"
        case .perKey: return "per-key colors"
        }
    }

    var readCommand: UInt8 {
        switch self {
        case .config: return 0x84
        case .palette: return 0x8A
        case .keymap: return 0x83
        case .perKey: return 0x86
        }
    }

    var writeCommand: UInt8 { readCommand & 0x7F }

    var target: UInt8 {
        if case .keymap(let l) = self { return UInt8(l.rawValue) }
        return 0
    }

    var length: Int {
        switch self {
        case .config: return 128
        case .palette: return 512
        case .keymap: return 512
        case .perKey: return 378
        }
    }

    var isKeymap: Bool {
        if case .keymap = self { return true }
        return false
    }

    func readRequest() -> [UInt8] {
        Packet.make(command: readCommand, target: target, length: length)
    }

    func writePacket(_ payload: [UInt8]) throws -> [UInt8] {
        guard payload.count == length else { throw F75Error.length(expected: length, actual: payload.count) }
        try validate(payload)
        var p = Packet.make(command: writeCommand, target: target, length: length)
        p.replaceSubrange(F75.headerSize..<(F75.headerSize + length), with: payload)
        return p
    }

    func decode(_ reply: [UInt8]) throws -> [UInt8] {
        let allowed = isKeymap ? [F75.reportSize] : [F75.reportSize, F75.headerSize + length]
        guard allowed.contains(reply.count) else {
            throw F75Error.length(expected: F75.headerSize + length, actual: reply.count)
        }
        let req = readRequest()
        guard reply[0] == F75.reportID,
              reply[1] == readCommand || reply[1] == writeCommand,
              Array(reply[2..<8]) == Array(req[2..<8]) else {
            throw F75Error.header(name)
        }
        let payload = Array(reply[F75.headerSize..<(F75.headerSize + length)])
        try validate(payload)
        return payload
    }

    func validate(_ payload: [UInt8]) throws {
        switch self {
        case .config:
            guard payload[126] == 0x5A, payload[127] == 0xA5 else { throw F75Error.signature(name) }
        case .palette:
            guard payload[506] == 0x5A, payload[507] == 0xA5 else { throw F75Error.signature(name) }
        case .keymap:
            guard payload[510] == 0x5A, payload[511] == 0xA5 else { throw F75Error.signature(name) }
        case .perKey:
            break
        }
    }
}

// MARK: - Lighting

struct RGB: Codable, Hashable {
    var r: UInt8
    var g: UInt8
    var b: UInt8
    static let black = RGB(r: 0, g: 0, b: 0)
    static let white = RGB(r: 255, g: 255, b: 255)
}

struct Effect: Identifiable, Hashable {
    let id: Int
    let name: String

    var supportsColor: Bool { id == 1 || id == 2 || (4...14).contains(id) || id == 18 }
    var supportsSpeed: Bool { (2...18).contains(id) }
    var hasParameters: Bool { (1...18).contains(id) }
    var isPerKey: Bool { id == Effect.perKeyID }

    static let perKeyID = 21
    static let all: [Effect] = [
        Effect(id: 0, name: "Off"),
        Effect(id: 1, name: "Solid"),
        Effect(id: 2, name: "Breathing"),
        Effect(id: 3, name: "Rainbow"),
        Effect(id: 4, name: "Flash away"),
        Effect(id: 5, name: "Raindrops"),
        Effect(id: 6, name: "Color wheel"),
        Effect(id: 7, name: "Ripples"),
        Effect(id: 8, name: "Stars"),
        Effect(id: 9, name: "Fade out"),
        Effect(id: 10, name: "Snake"),
        Effect(id: 11, name: "Neon stream"),
        Effect(id: 12, name: "Reactive"),
        Effect(id: 13, name: "Sine wave"),
        Effect(id: 14, name: "Scanner"),
        Effect(id: 15, name: "Windmill"),
        Effect(id: 16, name: "Waterfall"),
        Effect(id: 17, name: "Blossom"),
        Effect(id: 18, name: "Storm"),
        Effect(id: 21, name: "Per-key colors"),
    ]

    static func named(_ id: Int) -> Effect {
        all.first { $0.id == id } ?? Effect(id: id, name: "Unknown (\(id))")
    }
}

struct LightingSettings: Codable, Hashable {
    var effect: Int
    var brightness: Int   // 0...9
    var speed: Int        // 0...4
    var colorful: Bool
}

struct ConfigBank: Equatable {
    var bytes: [UInt8]

    var effect: Int { Int(bytes[10]) }

    func lighting() -> LightingSettings {
        let e = effect
        guard (1...18).contains(e) else {
            return LightingSettings(effect: e, brightness: 0, speed: 0, colorful: false)
        }
        let o = 56 + 2 * e
        return LightingSettings(
            effect: e,
            brightness: Int(min(bytes[o], 9)),
            speed: Int(min(bytes[o + 1] >> 4, 4)),
            colorful: (bytes[o + 1] & 0x0F) == 7
        )
    }

    func with(_ s: LightingSettings) throws -> ConfigBank {
        guard (0...18).contains(s.effect) || s.effect == Effect.perKeyID else {
            throw F75Error.unsupported("Unknown lighting effect \(s.effect).")
        }
        guard (0...9).contains(s.brightness) else { throw F75Error.unsupported("Brightness must be 0 to 9.") }
        guard (0...4).contains(s.speed) else { throw F75Error.unsupported("Speed must be 0 to 4.") }
        var next = self
        next.bytes[9] = s.effect == Effect.perKeyID ? 1 : 0
        next.bytes[10] = UInt8(s.effect)
        if s.effect == Effect.perKeyID {
            next.bytes[11] = 0x20
        } else if s.effect != 0 {
            let o = 56 + 2 * s.effect
            next.bytes[o] = UInt8(s.brightness)
            let speedBits: UInt8 = s.effect == 1 ? (next.bytes[o + 1] & 0xF0) : UInt8(s.speed) << 4
            let colorBits: UInt8
            if Effect.named(s.effect).supportsColor {
                colorBits = s.colorful ? 7 : 0
            } else {
                colorBits = next.bytes[o + 1] & 0x0F
            }
            next.bytes[o + 1] = speedBits | colorBits
        }
        return next
    }

    var sleepSeconds: Int { Int(bytes[24]) * 30 }

    func withSleep(_ seconds: Int) throws -> ConfigBank {
        guard F75.sleepChoices.contains(seconds) else {
            throw F75Error.unsupported("Sleep time must be one of the keyboard's supported values.")
        }
        var next = self
        next.bytes[24] = UInt8(seconds / 30)
        return next
    }
}

struct PaletteBank: Equatable {
    var bytes: [UInt8]

    func color(effect: Int) -> RGB? {
        guard (1...18).contains(effect) else { return nil }
        let o = 21 * effect
        return RGB(r: bytes[o], g: bytes[o + 1], b: bytes[o + 2])
    }

    func with(color: RGB, effect: Int) throws -> PaletteBank {
        guard Effect.named(effect).supportsColor else {
            throw F75Error.unsupported("This effect has no adjustable color.")
        }
        var next = self
        let o = 21 * effect
        next.bytes[o] = color.r
        next.bytes[o + 1] = color.g
        next.bytes[o + 2] = color.b
        return next
    }
}

struct PerKeyBank: Equatable {
    var bytes: [UInt8]   // 126 red, 126 green, 126 blue

    static let slots = 126

    func color(at index: Int) -> RGB {
        guard (0..<PerKeyBank.slots).contains(index) else { return .black }
        return RGB(r: bytes[index], g: bytes[126 + index], b: bytes[252 + index])
    }

    mutating func set(_ c: RGB, at index: Int) {
        guard (0..<PerKeyBank.slots).contains(index) else { return }
        bytes[index] = c.r
        bytes[126 + index] = c.g
        bytes[252 + index] = c.b
    }
}

// MARK: - Key mapping

enum KeyAction: Codable, Hashable {
    case key(UInt16)     // keyboard usage, modifiers are 0xE0...0xE7
    case media(UInt16)   // consumer usage
    case mouse(UInt8)    // buttons 1...5
    case raw([UInt8])    // vendor action the app does not edit, kept as is

    init(record r: [UInt8]) {
        switch r[0] {
        case 0:
            let mod = r[1]
            if mod != 0, mod & (mod &- 1) == 0, r[2] == 0, r[3] == 0 {
                self = .key(0xE0 + UInt16(mod.trailingZeroBitCount))
            } else if mod == 0 {
                self = .key(UInt16(r[2]) << 8 | UInt16(r[3]))
            } else {
                self = .raw(r)
            }
        case 1:
            if (1...5).contains(r[1]), r[2] == 1, r[3] == 0 { self = .mouse(r[1]) } else { self = .raw(r) }
        case 2:
            if r[1] == 0 { self = .media(UInt16(r[2]) << 8 | UInt16(r[3])) } else { self = .raw(r) }
        default:
            self = .raw(r)
        }
    }

    func record() throws -> [UInt8] {
        switch self {
        case .key(let u):
            if (0xE0...0xE7).contains(u) {
                return [0, UInt8(1) << UInt8(u - 0xE0), 0, 0]
            }
            guard u > 0, u <= 0xFF else { throw F75Error.unsupported("Keys cannot be disabled or mapped to unknown codes.") }
            return [0, 0, 0, UInt8(u)]
        case .media(let u):
            guard MediaKey.hardware.contains(where: { $0.usage == u }) else {
                throw F75Error.unsupported("The keyboard does not support that media action.")
            }
            return [2, 0, UInt8(u >> 8), UInt8(u & 0xFF)]
        case .mouse(let b):
            guard (1...5).contains(b) else { throw F75Error.unsupported("Mouse button must be 1 to 5.") }
            return [1, b, 1, 0]
        case .raw(let r):
            return r
        }
    }

    var label: String {
        switch self {
        case .key(let u): return KeyCatalog.name(forUsage: u)
        case .media(let u): return MediaKey.name(for: u)
        case .mouse(let b): return ["", "Left click", "Right click", "Middle click", "Mouse 4", "Mouse 5"][Int(b)]
        case .raw(let r): return r == [13, 0, 0, 0] ? "Fn" : "Vendor"
        }
    }
}

struct KeymapBank: Equatable {
    var layer: Layer
    var bytes: [UInt8]   // 512 bytes, 4 per slot, signature in the last slot

    func action(at index: Int) -> KeyAction? {
        guard (0...126).contains(index) else { return nil }
        let o = 4 * index
        return KeyAction(record: Array(bytes[o..<(o + 4)]))
    }

    mutating func set(_ action: KeyAction, at index: Int) throws {
        guard (0...126).contains(index) else { throw F75Error.unsupported("Key position out of range.") }
        guard !F75.protectedSourceIndices.contains(index) else {
            throw F75Error.unsupported("F1 to F12 and Fn are reserved by the keyboard firmware.")
        }
        let r = try action.record()
        bytes.replaceSubrange((4 * index)..<(4 * index + 4), with: r)
    }

    /// Confirms the ANSI layout: Fn at slot 53 and Right Ctrl, not Fn, at slot 59.
    func validateANSI() throws {
        guard layer == .base else { return }
        let fn = Array(bytes[(4 * 53)..<(4 * 53 + 4)])
        let rctrl = Array(bytes[(4 * 59)..<(4 * 59 + 4)])
        guard fn == [13, 0, 0, 0], rctrl != [13, 0, 0, 0] else { throw F75Error.layoutMismatch }
    }
}

/// Physical key position on the original ANSI F75, keyed by the key's factory HID usage.
func matrixIndex(forUsage usage: UInt16) -> Int? {
    let letters = [9, 34, 22, 21, 20, 27, 33, 39, 50, 45, 51, 57, 46, 40, 56, 62, 8, 26, 15, 32, 44, 28, 14, 16, 38, 10]
    switch usage {
    case 4...29: return letters[Int(usage - 4)]
    case 30...38: return 7 + 6 * Int(usage - 30)
    case 39: return 61
    case 40: return 81
    case 41: return 0
    case 42: return 79
    case 43: return 2
    case 44: return 35
    case 45: return 67
    case 46: return 73
    case 47: return 68
    case 48: return 74
    case 49: return 80
    case 51: return 63
    case 52: return 69
    case 53: return 1
    case 54: return 52
    case 55: return 58
    case 56: return 64
    case 57: return 3
    case 58...69: return 12 + 6 * Int(usage - 58)
    case 75: return 86
    case 76: return 85
    case 77: return 88
    case 78: return 87
    case 79: return 89
    case 80: return 77
    case 81: return 83
    case 82: return 82
    case 224: return 5
    case 225: return 4
    case 226: return 17
    case 227: return 11
    case 228: return 59
    case 229: return 70
    default: return nil
    }
}

struct MediaKey: Identifiable, Hashable {
    let usage: UInt16
    let name: String
    var id: UInt16 { usage }

    /// The fourteen consumer actions the keyboard firmware accepts.
    static let hardware: [MediaKey] = [
        MediaKey(usage: 0xCD, name: "Play / pause"),
        MediaKey(usage: 0xB5, name: "Next track"),
        MediaKey(usage: 0xB6, name: "Previous track"),
        MediaKey(usage: 0xB7, name: "Stop"),
        MediaKey(usage: 0xE9, name: "Volume up"),
        MediaKey(usage: 0xEA, name: "Volume down"),
        MediaKey(usage: 0xE2, name: "Mute"),
        MediaKey(usage: 0x6F, name: "Brightness up"),
        MediaKey(usage: 0x70, name: "Brightness down"),
        MediaKey(usage: 0x183, name: "Media player"),
        MediaKey(usage: 0x223, name: "Browser home"),
        MediaKey(usage: 0x192, name: "Calculator"),
        MediaKey(usage: 0x18A, name: "Email"),
        MediaKey(usage: 0x194, name: "File browser"),
    ]

    static func name(for usage: UInt16) -> String {
        hardware.first { $0.usage == usage }?.name ?? String(format: "Media 0x%X", usage)
    }
}
