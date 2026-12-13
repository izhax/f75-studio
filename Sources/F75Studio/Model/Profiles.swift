import Foundation
import AppKit

/// A 1:1 key remap applied by macOS to the F75 only (via hidutil). Works with modifiers and Caps Lock.
struct MacRemap: Codable, Identifiable, Hashable {
    var id = UUID()
    var fromUsage: UInt16              // physical F75 key
    var toUsage: UInt16                // keyboard usage, or consumer usage when toMedia is true
    var toMedia: Bool = false

    var targetLabel: String { toMedia ? MediaKey.name(for: toUsage) : KeyCatalog.name(forUsage: toUsage) }
}

struct ModifierSet: OptionSet, Codable, Hashable {
    let rawValue: Int
    static let command = ModifierSet(rawValue: 1)
    static let option = ModifierSet(rawValue: 2)
    static let control = ModifierSet(rawValue: 4)
    static let shift = ModifierSet(rawValue: 8)
    static let hyper: ModifierSet = [.command, .option, .control, .shift]

    var symbols: String {
        var s = ""
        if contains(.control) { s += "⌃" }
        if contains(.option) { s += "⌥" }
        if contains(.shift) { s += "⇧" }
        if contains(.command) { s += "⌘" }
        return s
    }

    var cgFlags: CGEventFlags {
        var f: CGEventFlags = []
        if contains(.command) { f.insert(.maskCommand) }
        if contains(.option) { f.insert(.maskAlternate) }
        if contains(.control) { f.insert(.maskControl) }
        if contains(.shift) { f.insert(.maskShift) }
        return f
    }

    init(rawValue: Int) { self.rawValue = rawValue }

    init(cgFlags f: CGEventFlags) {
        var m: ModifierSet = []
        if f.contains(.maskCommand) { m.insert(.command) }
        if f.contains(.maskAlternate) { m.insert(.option) }
        if f.contains(.maskControl) { m.insert(.control) }
        if f.contains(.maskShift) { m.insert(.shift) }
        self = m
    }

    init(nsFlags f: NSEvent.ModifierFlags) {
        var m: ModifierSet = []
        if f.contains(.command) { m.insert(.command) }
        if f.contains(.option) { m.insert(.option) }
        if f.contains(.control) { m.insert(.control) }
        if f.contains(.shift) { m.insert(.shift) }
        self = m
    }
}

struct Shortcut: Codable, Hashable {
    var keyCode: UInt16
    var modifiers: ModifierSet
    var label: String { modifiers.symbols + KeyCatalog.name(forMacKeyCode: keyCode) }
}

enum Trigger: Codable, Hashable {
    /// A physical F75 key. Scoped to the F75 only.
    case f75Key(UInt16)
    /// A key combination from any keyboard.
    case shortcut(Shortcut)

    var label: String {
        switch self {
        case .f75Key(let u): return "F75 " + (F75Layout.key(forUsage: u)?.label ?? KeyCatalog.name(forUsage: u))
        case .shortcut(let s): return s.label
        }
    }
}

enum PlayMode: String, Codable, CaseIterable, Identifiable {
    case once, repeatCount, whileHeld, toggle
    var id: String { rawValue }
    var title: String {
        switch self {
        case .once: return "Play once"
        case .repeatCount: return "Repeat a set number of times"
        case .whileHeld: return "Repeat while held"
        case .toggle: return "Press to start, press again to stop"
        }
    }
}

enum HoldAction: Codable, Hashable {
    case modifiers(ModifierSet)
    case layer(UUID)
}

enum ActionKind: Codable, Hashable {
    /// Tap sends one shortcut, hold acts as modifiers or a layer.
    case tapHold(tap: Shortcut, hold: HoldAction)
    /// Turns a software layer on while held, or flips it on each press.
    case layer(UUID, toggle: Bool)
    case shortcut(Shortcut)
    case macro(UUID)
    case text(String)
    case openApp(String)      // path to .app
    case openURL(String)
    case shell(String)
    case hyper                // hold to add ⌃⌥⇧⌘ to other keys

    var title: String {
        switch self {
        case .shortcut(let s): return "Send " + s.label
        case .macro: return "Run macro"
        case .text(let t): return "Type \"\(t.prefix(24))\""
        case .openApp(let p): return "Open " + URL(fileURLWithPath: p).deletingPathExtension().lastPathComponent
        case .openURL(let u): return "Open " + u
        case .shell(let c): return "Run " + c.prefix(30)
        case .hyper: return "Hyper key (⌃⌥⇧⌘)"
        case .tapHold(let tap, let hold):
            switch hold {
            case .modifiers(let m): return "Tap \(tap.label), hold \(m.symbols)"
            case .layer: return "Tap \(tap.label), hold for layer"
            }
        case .layer(_, let toggle): return toggle ? "Toggle layer" : "Layer while held"
        }
    }
}

struct ActionBinding: Codable, Identifiable, Hashable {
    var id = UUID()
    var trigger: Trigger
    var action: ActionKind
    var mode: PlayMode = .once
    var repeatCount: Int = 2
    var enabled = true
}

enum MacroStep: Codable, Hashable {
    case key(keyCode: UInt16, down: Bool)
    case delay(ms: Int)
    case text(String)

    var label: String {
        switch self {
        case .key(let c, let down): return "\(down ? "Press" : "Release") \(KeyCatalog.name(forMacKeyCode: c))"
        case .delay(let ms): return "Wait \(ms) ms"
        case .text(let t): return "Type \"\(t)\""
        }
    }
}

struct Macro: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var steps: [MacroStep] = []
}

/// One key's output while a software layer is on. Source is the macOS key code of the physical key.
struct LayerKey: Codable, Hashable, Identifiable {
    var id: UInt16 { fromKeyCode }
    var fromKeyCode: UInt16
    var output: Shortcut
}

struct SoftLayer: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var keys: [LayerKey] = []

    func output(for code: UInt16) -> Shortcut? { keys.first { $0.fromKeyCode == code }?.output }
}

struct LightingPreset: Codable, Hashable {
    var settings: LightingSettings
    var color: RGB?
}

struct Profile: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    /// Bundle identifiers of apps that switch to this profile. Empty means it is a manual profile.
    var apps: [String] = []
    var remaps: [MacRemap] = []
    var bindings: [ActionBinding] = []
    var layers: [SoftLayer] = []
    /// Optional lighting written to the keyboard when this profile activates. Needs the cable.
    var lighting: LightingPreset?

    func layer(_ id: UUID) -> SoftLayer? { layers.first { $0.id == id } }

    init(name: String) { self.name = name }

    // Tolerant decoding so profile files from older versions still load.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Profile"
        apps = try c.decodeIfPresent([String].self, forKey: .apps) ?? []
        remaps = try c.decodeIfPresent([MacRemap].self, forKey: .remaps) ?? []
        bindings = try c.decodeIfPresent([ActionBinding].self, forKey: .bindings) ?? []
        layers = try c.decodeIfPresent([SoftLayer].self, forKey: .layers) ?? []
        lighting = try c.decodeIfPresent(LightingPreset.self, forKey: .lighting)
    }
}

struct StoreFile: Codable {
    var profiles: [Profile]
    var macros: [Macro]
    var defaultProfileID: UUID
    var autoSwitch: Bool
    var expansions: [TextExpansion] = []
}

extension StoreFile {
    // Files saved before text expansion existed have no `expansions` key. The other fields stay required.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        profiles = try c.decode([Profile].self, forKey: .profiles)
        macros = try c.decode([Macro].self, forKey: .macros)
        defaultProfileID = try c.decode(UUID.self, forKey: .defaultProfileID)
        autoSwitch = try c.decode(Bool.self, forKey: .autoSwitch)
        expansions = try c.decodeIfPresent([TextExpansion].self, forKey: .expansions) ?? []
    }
}

@MainActor
final class ProfileStore: ObservableObject {
    @Published var profiles: [Profile] = []
    @Published var macros: [Macro] = []
    /// Text expansions are global, not per profile.
    @Published private(set) var expansions: [TextExpansion] = []
    @Published var defaultProfileID: UUID
    @Published var autoSwitch = true
    @Published private(set) var activeProfileID: UUID
    @Published private(set) var frontmostBundleID: String? = nil

    /// Called whenever the active profile or its content changes.
    var onActiveProfileChange: ((Profile) -> Void)?

    private var url: URL { AppPaths.support.appendingPathComponent("profiles.json") }
    private var observer: NSObjectProtocol?

    init() {
        let starter = Profile(name: "Default")
        profiles = [starter]
        defaultProfileID = starter.id
        activeProfileID = starter.id
        load()
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            Task { @MainActor in self?.appActivated(app?.bundleIdentifier) }
        }
        frontmostBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }

    var activeProfile: Profile {
        profiles.first { $0.id == activeProfileID } ?? profiles[0]
    }

    func macro(_ id: UUID) -> Macro? { macros.first { $0.id == id } }

    private func appActivated(_ bundleID: String?) {
        guard bundleID != Bundle.main.bundleIdentifier else { return }
        frontmostBundleID = bundleID
        guard autoSwitch else { return }
        let match = profiles.first { p in bundleID.map { p.apps.contains($0) } ?? false }
        activate(match?.id ?? defaultProfileID)
    }

    func activate(_ id: UUID) {
        guard profiles.contains(where: { $0.id == id }) else { return }
        let changed = id != activeProfileID
        activeProfileID = id
        if changed { onActiveProfileChange?(activeProfile) }
    }

    /// Saves and, only when the active profile (or something it depends on) changed,
    /// pokes the app with the active profile. Edits to inactive profiles never reconfigure
    /// the engine, so held layers and tap-holds are not torn down mid-use.
    private func commit(_ notify: Bool = false) {
        save()
        if notify { onActiveProfileChange?(activeProfile) }
    }

    func addProfile(named name: String) -> Profile {
        let p = Profile(name: name)
        profiles.append(p)
        commit()
        return p
    }

    func deleteProfile(_ id: UUID) {
        guard id != defaultProfileID else { return }
        profiles.removeAll { $0.id == id }
        if activeProfileID == id {
            activeProfileID = defaultProfileID
            commit(true)
        } else {
            commit()
        }
    }

    func update(_ profile: Profile) {
        guard let i = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[i] = profile
        commit(profile.id == activeProfileID)
    }

    func deleteLayer(_ layerID: UUID, from profileID: UUID) {
        guard let i = profiles.firstIndex(where: { $0.id == profileID }) else { return }
        profiles[i].layers.removeAll { $0.id == layerID }
        profiles[i].bindings.removeAll { b in
            switch b.action {
            case .layer(let id, _): return id == layerID
            case .tapHold(_, .layer(let id)): return id == layerID
            default: return false
            }
        }
        commit(profileID == activeProfileID)
    }

    func update(_ macro: Macro) {
        if let i = macros.firstIndex(where: { $0.id == macro.id }) {
            macros[i] = macro
        } else {
            macros.append(macro)
        }
        // Macros are shared inputs to the active profile, so edits reach the engine.
        commit(true)
    }

    func deleteMacro(_ id: UUID) {
        macros.removeAll { $0.id == id }
        var touchedActive = false
        for i in profiles.indices {
            let before = profiles[i].bindings.count
            profiles[i].bindings.removeAll { b in
                if case .macro(let m) = b.action { return m == id }
                return false
            }
            if profiles[i].bindings.count != before && profiles[i].id == activeProfileID { touchedActive = true }
        }
        commit(touchedActive)
    }

    // MARK: Text expansions

    /// Adds the expansion, or replaces the one with the same id.
    func update(_ expansion: TextExpansion) {
        if let i = expansions.firstIndex(where: { $0.id == expansion.id }) {
            expansions[i] = expansion
        } else {
            expansions.append(expansion)
        }
        // Like macros, expansions are shared inputs, so edits reach the engine.
        commit(true)
    }

    func deleteExpansion(_ id: UUID) {
        expansions.removeAll { $0.id == id }
        commit(true)
    }

    // MARK: Persistence

    func save() {
        let file = StoreFile(profiles: profiles, macros: macros, defaultProfileID: defaultProfileID, autoSwitch: autoSwitch, expansions: expansions)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? enc.encode(file).write(to: url, options: .atomic)
    }

    private func load() {
        guard let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(StoreFile.self, from: data),
              !file.profiles.isEmpty else { return }
        profiles = file.profiles
        macros = file.macros
        expansions = file.expansions
        defaultProfileID = file.profiles.contains { $0.id == file.defaultProfileID } ? file.defaultProfileID : file.profiles[0].id
        autoSwitch = file.autoSwitch
        activeProfileID = defaultProfileID
    }

    func exportData() throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(StoreFile(profiles: profiles, macros: macros, defaultProfileID: defaultProfileID, autoSwitch: autoSwitch, expansions: expansions))
    }

    /// Returns a short note describing anything repaired or dropped, or nil when the file was clean.
    @discardableResult
    func importData(_ data: Data) throws -> String? {
        var file = try JSONDecoder().decode(StoreFile.self, from: data)
        guard !file.profiles.isEmpty else { throw F75Error.unsupported("The file has no profiles.") }

        var warnings: [String] = []
        let macroIDs = Set(file.macros.map { $0.id })
        var seenNames: Set<String> = []

        for i in file.profiles.indices {
            var p = file.profiles[i]
            if p.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                p.name = "Profile"
                warnings.append("An unnamed profile was renamed to \"Profile\".")
            }
            let nameKey = p.name.lowercased()
            if seenNames.contains(nameKey) {
                p.name += " 2"
                warnings.append("Profile name \"\(p.name)\" was duplicated.")
            }
            seenNames.insert(nameKey)

            let layerIDs = Set(p.layers.map { $0.id })
            let before = p.bindings.count
            p.bindings.removeAll { b in
                switch b.action {
                case .macro(let id): return !macroIDs.contains(id)
                case .layer(let id, _): return !layerIDs.contains(id)
                case .tapHold(_, .layer(let id)): return !layerIDs.contains(id)
                default: return false
                }
            }
            if p.bindings.count != before {
                warnings.append("Removed actions in \"\(p.name)\" that referenced missing macros or layers.")
            }
            file.profiles[i] = p
        }

        // Expansions that could never fire (empty or with spaces) and repeated abbreviations are dropped.
        var seenAbbreviations: Set<String> = []
        let validExpansions = file.expansions.filter { e in
            guard !e.abbreviation.isEmpty,
                  !e.abbreviation.contains(where: { $0.isWhitespace || $0.isNewline }),
                  !seenAbbreviations.contains(e.abbreviation) else { return false }
            seenAbbreviations.insert(e.abbreviation)
            return true
        }
        let droppedExpansions = file.expansions.count - validExpansions.count
        if droppedExpansions > 0 {
            warnings.append("Skipped \(droppedExpansions) text expansion\(droppedExpansions == 1 ? "" : "s") with an empty, spaced or repeated abbreviation.")
        }

        profiles = file.profiles
        macros = file.macros
        expansions = validExpansions
        defaultProfileID = file.profiles.contains { $0.id == file.defaultProfileID } ? file.defaultProfileID : file.profiles[0].id
        autoSwitch = file.autoSwitch
        activeProfileID = defaultProfileID
        commit(true)
        return warnings.isEmpty ? nil : warnings.joined(separator: " ")
    }
}
