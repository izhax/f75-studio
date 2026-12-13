import Foundation
import SwiftUI

/// Everything read from the keyboard in one pass.
struct DeviceSnapshot: Equatable {
    var config: ConfigBank
    var palette: PaletteBank
    var baseMap: KeymapBank
    var fnMap: KeymapBank
    var perKey: PerKeyBank

    func keymap(_ layer: Layer) -> KeymapBank { layer == .base ? baseMap : fnMap }

    func payload(_ bank: Bank) -> [UInt8] {
        switch bank {
        case .config: return config.bytes
        case .palette: return palette.bytes
        case .keymap(let l): return keymap(l).bytes
        case .perKey: return perKey.bytes
        }
    }
}

/// Raw copy of every bank, written to disk before any change.
struct DeviceBackup: Codable, Identifiable {
    var id: String { fileName }
    var fileName: String
    var date: Date
    var note: String
    var identity: String
    var config: Data
    var palette: Data
    var baseMap: Data
    var fnMap: Data
    var perKey: Data

    init(snapshot s: DeviceSnapshot, identity: [UInt8], note: String) {
        let d = Date()
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss-SSS"
        fileName = "backup-\(f.string(from: d)).json"
        date = d
        self.note = note
        self.identity = hexString(identity)
        config = Data(s.config.bytes)
        palette = Data(s.palette.bytes)
        baseMap = Data(s.baseMap.bytes)
        fnMap = Data(s.fnMap.bytes)
        perKey = Data(s.perKey.bytes)
    }

    func snapshot() throws -> DeviceSnapshot {
        let s = DeviceSnapshot(
            config: ConfigBank(bytes: [UInt8](config)),
            palette: PaletteBank(bytes: [UInt8](palette)),
            baseMap: KeymapBank(layer: .base, bytes: [UInt8](baseMap)),
            fnMap: KeymapBank(layer: .fn, bytes: [UInt8](fnMap)),
            perKey: PerKeyBank(bytes: [UInt8](perKey))
        )
        for bank in [Bank.config, .palette, .keymap(.base), .keymap(.fn), .perKey] {
            let p = s.payload(bank)
            guard p.count == bank.length else { throw F75Error.length(expected: bank.length, actual: p.count) }
            try bank.validate(p)
        }
        return s
    }
}

enum AppPaths {
    static var support: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("F75Studio", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var backups: URL {
        let dir = support.appendingPathComponent("Backups", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}

@MainActor
final class KeyboardService: ObservableObject {
    @Published private(set) var connected = false
    @Published private(set) var snapshot: DeviceSnapshot? {
        didSet { snapshotDate = snapshot == nil ? nil : Date() }
    }
    /// When `snapshot` was last read from (or verified against) the keyboard.
    @Published private(set) var snapshotDate: Date?
    @Published private(set) var identity: [UInt8]?
    @Published private(set) var busy = false
    @Published var message: String?
    @Published var errorMessage: String?
    @Published private(set) var backups: [DeviceBackup] = []

    /// True while a live write is running or queued. Editors hold off reloading during this.
    @Published private(set) var liveActive = false

    let transport = HIDTransport()
    private var sessionBackedUp = false
    private var queuedLive: (DeviceSnapshot, String)?
    private let io = DispatchQueue(label: "f75.hid.io")

    var connectionHint: String? { transport.openError }
    /// Why the last settings read failed, if it did. Cleared on the next successful read.
    @Published private(set) var readError: String?
    /// The keyboard is plugged in but macOS will not let the app talk to it (Input Monitoring).
    var accessBlocked: Bool { connected && snapshot == nil && (transport.openError != nil || readError != nil) }

    init() {
        transport.onConnectionChange = { [weak self] isUp in
            Task { @MainActor in self?.connectionChanged(isUp) }
        }
        loadBackups()
        if transport.isConnected { connectionChanged(true) }
    }

    private func connectionChanged(_ isUp: Bool) {
        NSLog("F75Studio: connection %@", isUp ? "up" : "down")
        connected = isUp
        sessionBackedUp = false
        queuedLive = nil
        pendingApply = nil
        liveActive = false
        if isUp {
            reload()
        } else {
            snapshot = nil
            identity = nil
        }
        NotificationCenter.default.post(name: .f75ConnectionChanged, object: nil)
    }

    // MARK: Reading

    func reload() {
        run("Reading keyboard") { t -> ([UInt8], DeviceSnapshot) in
            let id = try t.readModelIdentity()
            guard id == F75.modelIdentity else { throw F75Error.wrongModel(hexString(id)) }
            return (id, try Self.readAll(t))
        } done: { result in
            self.identity = result.0
            self.snapshot = result.1
            self.sessionBackedUp = false
            self.message = "Keyboard settings loaded."
            self.readError = nil
            NSLog("F75Studio: settings loaded")
        } failed: {
            self.readError = self.errorMessage
        }
    }

    nonisolated private static func readAll(_ t: HIDTransport) throws -> DeviceSnapshot {
        DeviceSnapshot(
            config: ConfigBank(bytes: try t.read(.config)),
            palette: PaletteBank(bytes: try t.read(.palette)),
            baseMap: KeymapBank(layer: .base, bytes: try t.read(.keymap(.base))),
            fnMap: KeymapBank(layer: .fn, bytes: try t.read(.keymap(.fn))),
            perKey: PerKeyBank(bytes: try t.read(.perKey))
        )
    }

    // MARK: Writing

    /// Non-live write waiting to go out, queued while another write or reload is in flight.
    /// Keeping only the newest is enough: later requests supersede earlier ones.
    private var pendingApply: (DeviceSnapshot, String)?

    /// Applies a target snapshot. Only banks that differ are written, in the order the
    /// official app uses: key maps, per-key colors, effect colors, then configuration.
    /// A full backup is saved first and every written bank is read back and compared.
    func apply(_ target: DeviceSnapshot, note: String, completion: ((Bool) -> Void)? = nil) {
        guard let before = snapshot else {
            errorMessage = F75Error.notConnected.localizedDescription
            completion?(false)
            return
        }
        if busy {
            pendingApply = (target, note)
            message = "Waiting for the keyboard…"
            completion?(false)
            return
        }
        let backupsDir = AppPaths.backups
        run("Writing to keyboard") { t -> (DeviceSnapshot, DeviceBackup) in
            let id = try t.readModelIdentity()
            guard id == F75.modelIdentity else { throw F75Error.wrongModel(hexString(id)) }

            let fresh = try Self.readAll(t)
            // The keyboard can change on its own since the last read (switching between cable,
            // Bluetooth and 2.4 GHz, Fn lighting shortcuts). Keep those changes and lay only the
            // edits made in the app on top. Key maps are the exception: if they changed on both
            // sides, stop rather than guess.
            var target = target
            if fresh != before {
                NSLog("F75Studio: keyboard changed since last read: %@", Self.describeChanges(before, fresh))
                for layer in Layer.allCases
                where target.keymap(layer) != before.keymap(layer) && fresh.keymap(layer) != before.keymap(layer) {
                    throw F75Error.stale
                }
                target = Self.merge(edits: target, base: before, onto: fresh)
            }

            let changedMaps = Layer.allCases.filter { target.keymap($0) != fresh.keymap($0) }
            if !changedMaps.isEmpty || target.perKey != fresh.perKey {
                try fresh.baseMap.validateANSI()
            }
            if !changedMaps.isEmpty {
                try target.baseMap.validateANSI()
            }

            let backup = DeviceBackup(snapshot: fresh, identity: id, note: "Before: \(note)")
            let data = try JSONEncoder().encode(backup)
            try data.write(to: backupsDir.appendingPathComponent(backup.fileName), options: .atomic)

            var written: [Bank] = []
            for layer in changedMaps {
                try t.write(.keymap(layer), payload: target.keymap(layer).bytes)
                written.append(.keymap(layer))
            }
            if target.perKey != fresh.perKey {
                try t.write(.perKey, payload: target.perKey.bytes)
                written.append(.perKey)
            }
            if target.palette != fresh.palette {
                try t.write(.palette, payload: target.palette.bytes)
                written.append(.palette)
            }
            // The official app commits configuration after any color bank, even when unchanged.
            if target.config != fresh.config || !written.isEmpty {
                try t.write(.config, payload: target.config.bytes)
                written.append(.config)
            }

            let after = try Self.readAll(t)
            for bank in written where after.payload(bank) != target.payload(bank) {
                throw F75Error.verifyFailed(bank.name)
            }
            return (after, backup)
        } done: { result in
            self.snapshot = result.0
            self.backups.insert(result.1, at: 0)
            self.pruneBackups(keep: 100)
            self.message = "Saved: \(note)."
            self.drainPendingApply()
            completion?(true)
        } failed: {
            completion?(false)
            self.loadBackups()
            self.drainPendingApply()
        }
    }

    /// Three-way merge, byte by byte: bytes the app edited (target differs from base) come from
    /// target, every other byte comes from what is on the keyboard now.
    nonisolated static func merge(edits target: DeviceSnapshot, base: DeviceSnapshot, onto fresh: DeviceSnapshot) -> DeviceSnapshot {
        func m(_ t: [UInt8], _ b: [UInt8], _ f: [UInt8]) -> [UInt8] {
            guard t.count == b.count, b.count == f.count else { return t }
            return (0..<t.count).map { t[$0] != b[$0] ? t[$0] : f[$0] }
        }
        var out = fresh
        out.config.bytes = m(target.config.bytes, base.config.bytes, fresh.config.bytes)
        out.palette.bytes = m(target.palette.bytes, base.palette.bytes, fresh.palette.bytes)
        out.perKey.bytes = m(target.perKey.bytes, base.perKey.bytes, fresh.perKey.bytes)
        out.baseMap.bytes = m(target.baseMap.bytes, base.baseMap.bytes, fresh.baseMap.bytes)
        out.fnMap.bytes = m(target.fnMap.bytes, base.fnMap.bytes, fresh.fnMap.bytes)
        return out
    }

    /// Short list of which bytes changed, per bank, for the log.
    nonisolated static func describeChanges(_ a: DeviceSnapshot, _ b: DeviceSnapshot) -> String {
        let banks: [(String, [UInt8], [UInt8])] = [
            ("config", a.config.bytes, b.config.bytes), ("palette", a.palette.bytes, b.palette.bytes),
            ("perKey", a.perKey.bytes, b.perKey.bytes), ("base map", a.baseMap.bytes, b.baseMap.bytes),
            ("fn map", a.fnMap.bytes, b.fnMap.bytes),
        ]
        return banks.compactMap { name, x, y in
            let idx = (0..<min(x.count, y.count)).filter { x[$0] != y[$0] }
            guard !idx.isEmpty else { return nil }
            return "\(name) " + idx.prefix(12).map { "[\($0)] \(x[$0])→\(y[$0])" }.joined(separator: " ")
        }.joined(separator: "; ")
    }

    private func drainPendingApply() {
        guard let pending = pendingApply else { return }
        pendingApply = nil
        apply(pending.0, note: pending.1)
    }

    /// Fast path for live editing. The first write of a session does the full checks and a backup.
    /// Later writes send only the changed banks and read back just those. Requests made while a
    /// write is running are merged, so only the newest one is sent.
    func applyLive(_ target: DeviceSnapshot, note: String) {
        guard snapshot != nil else { return }
        if busy {
            queuedLive = (target, note)
            liveActive = true
            return
        }
        guard let before = snapshot, target != before else {
            liveActive = queuedLive != nil
            return
        }
        guard sessionBackedUp else {
            liveActive = true
            apply(target, note: note) { ok in
                self.sessionBackedUp = ok
                self.drainLive()
            }
            return
        }
        liveActive = true
        run("Updating keyboard") { t -> DeviceSnapshot in
            var after = before
            var written: [Bank] = []
            if target.perKey != before.perKey {
                try t.write(.perKey, payload: target.perKey.bytes)
                written.append(.perKey)
            }
            if target.palette != before.palette {
                try t.write(.palette, payload: target.palette.bytes)
                written.append(.palette)
            }
            if target.config != before.config || !written.isEmpty {
                try t.write(.config, payload: target.config.bytes)
                written.append(.config)
            }
            for bank in written {
                let back = try t.read(bank)
                guard back == target.payload(bank) else { throw F75Error.verifyFailed(bank.name) }
                switch bank {
                case .config: after.config = ConfigBank(bytes: back)
                case .palette: after.palette = PaletteBank(bytes: back)
                case .perKey: after.perKey = PerKeyBank(bytes: back)
                case .keymap: break
                }
            }
            return after
        } done: { after in
            self.snapshot = after
            self.message = "Saved: \(note)."
            self.drainPendingApply()
            self.drainLive()
        } failed: {
            self.queuedLive = nil
            self.liveActive = false
            self.sessionBackedUp = false
            self.reload()
            self.drainPendingApply()
        }
    }

    private func drainLive() {
        if let q = queuedLive {
            queuedLive = nil
            applyLive(q.0, note: q.1)
        } else {
            liveActive = false
        }
    }

    /// Builds the snapshot to write for a lighting change. `color` and `perKey` are screen
    /// colors; they are converted to raw LED values here (see LEDColor).
    nonisolated static func lightingTarget(_ base: DeviceSnapshot, _ s: LightingSettings, color: RGB?, perKey: PerKeyBank?) throws -> DeviceSnapshot {
        var target = base
        target.config = try target.config.with(s)
        if let color, Effect.named(s.effect).supportsColor, !s.colorful {
            let existing = base.palette.color(effect: s.effect) ?? .black
            target.palette = try target.palette.with(color: LEDColor.toDevice(color, keeping: existing), effect: s.effect)
        }
        if let perKey { target.perKey = LEDColor.perKeyToDevice(perKey, keeping: base.perKey) }
        return target
    }

    /// The effect color as it should look on screen.
    func screenColor(effect: Int) -> RGB? {
        snapshot?.palette.color(effect: effect).map(LEDColor.toScreen)
    }

    /// Per-key colors as they should look on screen.
    var screenPerKey: PerKeyBank? {
        snapshot.map { LEDColor.perKeyToScreen($0.perKey) }
    }

    /// Said instead of silently dropping a change when there is nothing to write against.
    private func reportNotLoaded() {
        errorMessage = connected
            ? "Keyboard settings aren't loaded, so this change wasn't sent. Click Reload from keyboard on the Keyboard screen."
            : "The F75 isn't connected by cable, so this change wasn't sent. Lighting and key maps need the cable."
    }

    func liveLighting(_ s: LightingSettings, color: RGB?, perKey: PerKeyBank?) {
        guard let base = queuedLive?.0 ?? snapshot else { reportNotLoaded(); return }
        do {
            let target = try Self.lightingTarget(base, s, color: color, perKey: perKey)
            applyLive(target, note: "lighting")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func applyLighting(_ s: LightingSettings, color: RGB?, perKey: PerKeyBank? = nil, note: String = "lighting change") {
        guard let base = snapshot else { reportNotLoaded(); return }
        do {
            let target = try Self.lightingTarget(base, s, color: color, perKey: perKey)
            apply(target, note: note)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func applySleep(_ seconds: Int) {
        guard var target = snapshot else { reportNotLoaded(); return }
        do {
            target.config = try target.config.withSleep(seconds)
            apply(target, note: "sleep timer")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func applyKeymaps(base: KeymapBank, fn: KeymapBank) {
        guard var target = snapshot else { reportNotLoaded(); return }
        target.baseMap = base
        target.fnMap = fn
        apply(target, note: "key mapping")
    }

    // MARK: Backups

    func createBackup(note: String) {
        guard let s = snapshot, let id = identity else { return }
        let backup = DeviceBackup(snapshot: s, identity: id, note: note)
        do {
            let data = try JSONEncoder().encode(backup)
            try data.write(to: AppPaths.backups.appendingPathComponent(backup.fileName), options: .atomic)
            backups.insert(backup, at: 0)
            message = "Backup saved."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Restores a backup. Key maps are only restored when the firmware control keys match,
    /// and a base map that would leave any physical key empty is refused.
    func restore(_ backup: DeviceBackup) {
        guard let current = snapshot else { reportNotLoaded(); return }
        do {
            guard backup.identity == hexString(F75.modelIdentity) else {
                throw F75Error.unsupported("That backup came from a different keyboard model.")
            }
            var target = try backup.snapshot()
            for layer in Layer.allCases {
                let saved = target.keymap(layer)
                let now = current.keymap(layer)
                let controlsMatch = F75.protectedSourceIndices.allSatisfy {
                    saved.bytes[(4 * $0)..<(4 * $0 + 4)] == now.bytes[(4 * $0)..<(4 * $0 + 4)]
                }
                let leavesKeyEmpty = layer == .base && F75Layout.keys.contains { key in
                    guard let m = key.matrix else { return false }
                    return Array(saved.bytes[(4 * m)..<(4 * m + 4)]) == [0, 0, 0, 0]
                }
                if !controlsMatch || leavesKeyEmpty {
                    if layer == .base { target.baseMap = now } else { target.fnMap = now }
                }
            }
            apply(target, note: "restore \(backup.fileName)")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadBackups() {
        let dir = AppPaths.backups
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        backups = files
            .filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(DeviceBackup.self, from: Data(contentsOf: $0)) }
            .sorted { $0.date > $1.date }
    }

    /// Keeps the newest automatic backups. Backups you create by hand are never pruned.
    private func pruneBackups(keep: Int) {
        let automatic = backups.filter { $0.note.hasPrefix("Before:") }
        guard automatic.count > keep else { return }
        for old in automatic.suffix(from: keep) { deleteBackup(old) }
    }

    func deleteBackup(_ backup: DeviceBackup) {
        try? FileManager.default.removeItem(at: AppPaths.backups.appendingPathComponent(backup.fileName))
        backups.removeAll { $0.fileName == backup.fileName }
    }

    /// Plain-text dump of every bank, for troubleshooting.
    func diagnostics() -> String {
        guard let s = snapshot else { return "Not connected." }
        var out = "F75 Studio diagnostics\nIdentity: \(identity.map(hexString) ?? "unknown")\n"
        for bank in [Bank.config, .palette, .keymap(.base), .keymap(.fn), .perKey] {
            out += "\n[\(bank.name)]\n"
            let p = s.payload(bank)
            stride(from: 0, to: p.count, by: 32).forEach { i in
                out += String(format: "%04X  ", i) + hexString(Array(p[i..<min(i + 32, p.count)])) + "\n"
            }
        }
        return out
    }

    // MARK: Plumbing

    private func run<T>(_ label: String,
                        _ work: @escaping (HIDTransport) throws -> T,
                        done: @escaping (T) -> Void,
                        failed: (() -> Void)? = nil) {
        guard !busy else { NSLog("F75Studio: %@ skipped, busy", label); return }
        busy = true
        errorMessage = nil
        message = "\(label)..."
        let t = transport
        io.async {
            let result = Result { try work(t) }
            Task { @MainActor in
                self.busy = false
                switch result {
                case .success(let value):
                    done(value)
                case .failure(let error):
                    NSLog("F75Studio: %@ failed: %@", label, error.localizedDescription)
                    self.message = nil
                    self.errorMessage = error.localizedDescription
                    failed?()
                }
            }
        }
    }
}

extension Notification.Name {
    static let f75ConnectionChanged = Notification.Name("f75ConnectionChanged")
}
