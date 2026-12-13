import Foundation

/// A global abbreviation, such as "slm" typed then space becoming "salam ".
struct TextExpansion: Codable, Identifiable, Hashable {
    var id = UUID()
    var abbreviation: String
    var expansion: String
    var enabled = true

    /// Why an abbreviation can't be used, or nil when it's fine. `others` are the other entries' abbreviations.
    static func problem(with abbreviation: String, others: [String]) -> String? {
        if abbreviation.isEmpty { return "Enter an abbreviation." }
        if abbreviation.contains(where: { $0.isWhitespace || $0.isNewline }) { return "Abbreviations can't contain spaces." }
        if others.contains(abbreviation) { return "\"\(abbreviation)\" is already used." }
        return nil
    }
}

/// Watches typed characters and spots abbreviations. Pure logic, no events: the engine feeds it
/// what was typed and acts on the returned match. The buffer lives only in memory.
struct TextExpander {
    enum Input: Equatable {
        /// Characters a key produced (from the key event's Unicode string).
        case typed(String)
        /// Characters from an auto-repeating key. Kept so the buffer stays in step, but never fires.
        case repeated(String)
        case backspace
        /// The caret may have moved or the context changed (arrows, clicks, ⌘/⌃ shortcuts, app switch).
        case reset
    }

    struct Match: Equatable {
        /// Characters to delete before typing (the abbreviation).
        var deleteCount: Int
        /// Text to type: the expansion, plus the delimiter when it's a printable character.
        var text: String
        /// True for Return, Enter and Tab: after typing `text`, send the original key again.
        var replayKey: Bool
        var abbreviation: String
        var expansion: String
    }

    static let maxBuffer = 64
    /// Typed as text after the expansion.
    static let textDelimiters: Set<Character> = [" ", ".", ",", ";", ":", "!", "?", ")", "]", "}", "\"", "'"]
    /// Re-sent as the original key after the expansion (Return, keypad Enter, Tab).
    static let keyDelimiters: Set<Character> = ["\r", "\n", "\u{3}", "\t"]

    private(set) var buffer = ""
    /// True once characters were dropped from the front, so the buffer start is no longer a word start.
    private var truncated = false
    /// Enabled entries, longest abbreviation first.
    private var entries: [TextExpansion] = []

    var isActive: Bool { !entries.isEmpty }

    init(_ list: [TextExpansion] = []) { setEntries(list) }

    mutating func setEntries(_ list: [TextExpansion]) {
        entries = list
            .filter { $0.enabled && !$0.abbreviation.isEmpty }
            .sorted { $0.abbreviation.count > $1.abbreviation.count }
        reset()
    }

    mutating func reset() {
        buffer = ""
        truncated = false
    }

    mutating func feed(_ input: Input) -> Match? {
        switch input {
        case .reset:
            reset()
            return nil
        case .backspace:
            if !buffer.isEmpty { buffer.removeLast() }
            return nil
        case .repeated(let s):
            guard Self.isTypable(s) else { reset(); return nil }
            append(s)
            return nil
        case .typed(let s):
            guard Self.isTypable(s) else { reset(); return nil }
            if s.count == 1, let ch = s.first,
               Self.textDelimiters.contains(ch) || Self.keyDelimiters.contains(ch),
               let entry = matchAtEnd() {
                let isKey = Self.keyDelimiters.contains(ch)
                reset()
                return Match(
                    deleteCount: entry.abbreviation.count,
                    text: isKey ? entry.expansion : entry.expansion + s,
                    replayKey: isKey,
                    abbreviation: entry.abbreviation,
                    expansion: entry.expansion
                )
            }
            append(s)
            return nil
        }
    }

    /// Longest enabled abbreviation the buffer ends with, at a word start.
    private func matchAtEnd() -> TextExpansion? {
        for e in entries where buffer.hasSuffix(e.abbreviation) {
            let before = buffer.dropLast(e.abbreviation.count)
            if let prev = before.last {
                if prev.isLetter || prev.isNumber { continue }
            } else if truncated {
                continue
            }
            return e
        }
        return nil
    }

    private mutating func append(_ s: String) {
        buffer += s
        if buffer.count > Self.maxBuffer {
            buffer.removeFirst(buffer.count - Self.maxBuffer)
            truncated = true
        }
    }

    /// Empty strings, control characters (other than the key delimiters) and the private-use
    /// characters macOS reports for arrows and function keys mean the key typed no ordinary text.
    static func isTypable(_ s: String) -> Bool {
        guard !s.isEmpty else { return false }
        if s.count == 1, let ch = s.first, keyDelimiters.contains(ch) { return true }
        for u in s.unicodeScalars {
            if u.properties.generalCategory == .control { return false }
            if (0xF700...0xF8FF).contains(u.value) { return false }
        }
        return true
    }
}
