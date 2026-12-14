import Foundation
import AppKit
import ApplicationServices

enum Permissions {
    static var canListen: Bool { CGPreflightListenEventAccess() }
    static var canPost: Bool { CGPreflightPostEventAccess() }
    static var allGranted: Bool { canListen && canPost }

    static func request() {
        _ = CGRequestListenEventAccess()
        _ = CGRequestPostEventAccess()
    }

    static func openSettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Watches keystrokes with a CGEvent tap and runs actions, macros, tap-hold keys and layers.
/// Events the app posts itself are tagged so the tap ignores them.
final class ActionEngine: ObservableObject {
    static let ownEventTag: Int64 = 0x0F75_57D0

    @Published private(set) var running = false
    @Published private(set) var recording = false
    @Published var recordDelays = true
    @Published private(set) var activeLayerNames: [String] = []
    /// Plain description of the last thing the engine did, for the in-app test area.
    @Published private(set) var lastFired: String?

    private func note(_ text: String) { lastFired = text }

    /// How long a tap-hold key must be held before it acts as its hold action.
    var tapHoldMs: Int {
        get { let v = UserDefaults.standard.integer(forKey: "tapHoldMs"); return v == 0 ? 200 : v }
        set { UserDefaults.standard.set(newValue, forKey: "tapHoldMs"); objectWillChange.send() }
    }

    var heatmap: HeatmapStore?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    // Active configuration, set from the main thread.
    private var profile = Profile(name: "")
    private var bindings: [ActionBinding] = []
    private var slotForUsage: [UInt16: UInt16] = [:]     // F75 usage to slot mac key code
    private var usageForSlot: [UInt16: UInt16] = [:]
    private var macros: [UUID: Macro] = [:]

    // Runtime state.
    private var heldModifiers: [UUID: ModifierSet] = [:]  // binding id to modifiers it holds
    private var momentaryLayers: [UUID: UUID] = [:]       // binding id to layer id
    private var toggledLayers: Set<UUID> = []
    private var pendingTapHolds: [UUID: PendingTapHold] = [:]
    private var layerRemapsDown: [UInt16: Shortcut] = [:] // keys pressed under a layer, so release matches
    /// Trigger keys currently held, by key code. Release is matched here rather than by re-checking
    /// modifiers, since a binding's own hold (Hyper, hold-for-modifiers) or the user letting go of a
    /// modifier first would otherwise make the release miss and leave modifiers stuck on.
    private var downBindings: [UInt16: ActionBinding] = [:]
    private var activeLoops: [UUID: MacroRun] = [:]
    private var recorded: [MacroStep] = []
    private var lastRecordTime: TimeInterval?
    private var recordHandler: (([MacroStep]) -> Void)?
    private let player = MacroPlayer()

    // Text expansion. The typed-text buffer lives only inside `expander`, in memory.
    private var expander = TextExpander()
    /// Its own serial queue, so a looping macro on `player` can never hold up an expansion.
    private let expansionPlayer = MacroPlayer()
    /// Jobs queued on `expansionPlayer` (expansions and held-back keys) that haven't finished posting.
    /// While any are pending, the user's keys are queued behind them so nothing lands mid-expansion.
    private var pendingPosts = 0
    /// Set while the expansion editor is open, so typing an expansion doesn't expand itself.
    @Published var expansionsPaused = false {
        didSet { expander.reset() }
    }

    private struct PendingTapHold {
        var binding: ActionBinding
        var engaged = false
        var timer: DispatchWorkItem?
    }

    private var extraModifiers: ModifierSet { heldModifiers.values.reduce(into: ModifierSet()) { $0.formUnion($1) } }

    private var activeLayers: [SoftLayer] {
        let ids = Set(momentaryLayers.values).union(toggledLayers)
        return profile.layers.filter { ids.contains($0.id) }
    }

    // MARK: Configuration

    /// Returns the F75 keys that need a trigger slot, so the remapper can route them to spare keys.
    func configure(profile p: Profile, macros allMacros: [Macro]) -> [(usage: UInt16, slotUsage: UInt16)] {
        resetRuntime()
        profile = p
        let enabled = p.bindings.filter { $0.enabled }
        var slots: [(usage: UInt16, slotUsage: UInt16)] = []
        var map: [UInt16: UInt16] = [:]
        for b in enabled {
            guard case .f75Key(let usage) = b.trigger, map[usage] == nil else { continue }
            guard slots.count < KeyCatalog.triggerSlots.count else { break }
            let slot = KeyCatalog.triggerSlots[slots.count]
            map[usage] = slot.macKeyCode
            slots.append((usage, slot.usage))
        }
        bindings = enabled
        slotForUsage = map
        usageForSlot = Dictionary(uniqueKeysWithValues: map.map { ($0.value, $0.key) })
        macros = Dictionary(uniqueKeysWithValues: allMacros.map { ($0.id, $0) })
        return slots
    }

    /// Expansions are global, so they're set on their own without resetting layers or tap-holds.
    func setExpansions(_ list: [TextExpansion]) {
        expander.setEntries(list)
    }

    /// Forget recent typing, for example when the frontmost app changes.
    func resetTypingBuffer() {
        expander.reset()
    }

    private func resetRuntime() {
        expander.reset()
        stopAllLoops()
        pendingTapHolds.values.forEach { $0.timer?.cancel() }
        pendingTapHolds = [:]
        heldModifiers = [:]
        momentaryLayers = [:]
        toggledLayers = []
        layerRemapsDown = [:]
        downBindings = [:]
        publishLayers()
    }

    // MARK: Tap lifecycle

    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }
        guard Permissions.allGranted else { return false }
        // Mouse clicks are only watched so text expansion forgets recent typing when the caret moves.
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue) | (1 << CGEventType.flagsChanged.rawValue)
            | (1 << CGEventType.leftMouseDown.rawValue) | (1 << CGEventType.rightMouseDown.rawValue)
            | (1 << CGEventType.otherMouseDown.rawValue)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(mask),
            callback: { _, type, event, ctx in
                guard let ctx else { return Unmanaged.passUnretained(event) }
                let engine = Unmanaged<ActionEngine>.fromOpaque(ctx).takeUnretainedValue()
                return engine.handle(type: type, event: event)
            },
            userInfo: ctx
        ) else { return false }
        tap = port
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        running = true
        return true
    }

    func stop() {
        resetRuntime()
        if let port = tap { CGEvent.tapEnable(tap: port, enable: false) }
        if let s = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
        tap = nil
        source = nil
        running = false
    }

    // MARK: Recording

    func startRecording(onFinish: @escaping ([MacroStep]) -> Void) {
        recorded = []
        lastRecordTime = nil
        recordHandler = onFinish
        recording = true
    }

    func stopRecording() {
        recording = false
        let steps = recorded
        recordHandler?(steps)
        recordHandler = nil
    }

    func play(_ macro: Macro) {
        _ = player.run(macro, mode: .once, count: 1)
    }

    // MARK: Event handling (main run loop)

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port = tap { CGEvent.tapEnable(tap: port, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        if type == .leftMouseDown || type == .rightMouseDown || type == .otherMouseDown {
            expander.reset()
            return Unmanaged.passUnretained(event)
        }
        if event.getIntegerValueField(.eventSourceUserData) == Self.ownEventTag {
            return Unmanaged.passUnretained(event)
        }

        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0

        if recording {
            record(type: type, keyCode: keyCode, flags: event.flags, isRepeat: isRepeat)
            return nil
        }

        guard type == .keyDown || type == .keyUp else { return Unmanaged.passUnretained(event) }
        let down = type == .keyDown

        if down && !isRepeat, let heatmap {
            heatmap.record(usage: usageForSlot[keyCode] ?? KeyCatalog.usage(forMacKeyCode: keyCode))
        }

        if let held = downBindings[keyCode] {
            if !down {
                downBindings[keyCode] = nil
                trigger(held, down: false)
            }
            return nil
        }
        if let binding = match(keyCode: keyCode, flags: event.flags) {
            if down {
                expander.reset()
                if !isRepeat {
                    downBindings[keyCode] = binding
                    trigger(binding, down: true)
                }
            } else {
                trigger(binding, down: false)
            }
            return nil
        }

        // Any other key settles pending tap-hold keys into their hold action first.
        if down { engagePendingHolds() }

        // Layer output.
        if down, !isRepeat, let out = activeLayers.reversed().lazy.compactMap({ $0.output(for: keyCode) }).first {
            layerRemapsDown[keyCode] = out
        }
        if let out = layerRemapsDown[keyCode] {
            if !down { layerRemapsDown[keyCode] = nil } else { expander.reset() }
            event.setIntegerValueField(.keyboardEventKeycode, value: Int64(out.keyCode))
            event.flags = event.flags.union(out.modifiers.cgFlags).union(extraModifiers.cgFlags)
            return passOrQueue(event)
        }

        let extra = extraModifiers
        if !extra.isEmpty { event.flags = event.flags.union(extra.cgFlags) }

        if down, expander.isActive, !expansionsPaused, let m = expander.feed(typingInput(keyCode: keyCode, event: event, isRepeat: isRepeat)) {
            expand(m, keyCode: keyCode, flags: event.flags)
            return nil
        }
        return passOrQueue(event)
    }

    // MARK: Text expansion

    private static let resetKeyCodes: Set<UInt16> = [
        0x7B, 0x7C, 0x7D, 0x7E,   // arrows
        0x73, 0x77, 0x74, 0x79,   // Home, End, Page Up, Page Down
        0x35, 0x75,               // Escape, forward delete
    ]

    private func typingInput(keyCode: UInt16, event: CGEvent, isRepeat: Bool) -> TextExpander.Input {
        if event.flags.contains(.maskCommand) || event.flags.contains(.maskControl) { return .reset }
        if Self.resetKeyCodes.contains(keyCode) { return .reset }
        if keyCode == 0x33 {
            // ⌥⌫ deletes a whole word, so the buffer can't follow it.
            return event.flags.contains(.maskAlternate) ? .reset : .backspace
        }
        var length = 0
        var chars = [UniChar](repeating: 0, count: 8)
        event.keyboardGetUnicodeString(maxStringLength: chars.count, actualStringLength: &length, unicodeString: &chars)
        let text = String(utf16CodeUnits: chars, count: min(length, chars.count))
        return isRepeat ? .repeated(text) : .typed(text)
    }

    /// Deletes the abbreviation and types the expansion, in order on the player queue.
    /// The delimiter key itself was swallowed; its text (or the key, for Return and Tab) follows the expansion.
    private func expand(_ m: TextExpander.Match, keyCode: UInt16, flags: CGEventFlags) {
        let replay = m.replayKey ? Shortcut(keyCode: keyCode, modifiers: ModifierSet(cgFlags: flags)) : nil
        enqueuePost { player in
            player.backspaceNow(m.deleteCount)
            player.typeNow(m.text)
            if let replay { player.tapNow(replay) }
        }
        var shown = m.expansion.replacingOccurrences(of: "\n", with: " ")
        if shown.count > 30 { shown = String(shown.prefix(30)) + "…" }
        note("Expanded \(m.abbreviation) → \(shown)")
    }

    /// Passes the key on, unless an expansion is still being typed: then it is held back and
    /// posted after it, so fast typing can't land in the middle of the expansion.
    private func passOrQueue(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        guard pendingPosts > 0, let copy = event.copy() else { return Unmanaged.passUnretained(event) }
        copy.setIntegerValueField(.eventSourceUserData, value: Self.ownEventTag)
        enqueuePost { _ in copy.post(tap: .cgSessionEventTap) }
        return nil
    }

    private func enqueuePost(_ work: @escaping (MacroPlayer) -> Void) {
        pendingPosts += 1
        expansionPlayer.enqueue { [weak self] player in
            work(player)
            DispatchQueue.main.async { self?.pendingPosts -= 1 }
        }
    }

    private func match(keyCode: UInt16, flags: CGEventFlags) -> ActionBinding? {
        var mods = ModifierSet(cgFlags: flags)
        mods.formUnion(extraModifiers)
        return bindings.first { b in
            switch b.trigger {
            case .f75Key(let usage):
                return slotForUsage[usage] == keyCode
            case .shortcut(let s):
                return s.keyCode == keyCode && s.modifiers == mods
            }
        }
    }

    private func trigger(_ b: ActionBinding, down: Bool) {
        switch b.action {
        case .hyper:
            if down { heldModifiers[b.id] = .hyper } else { heldModifiers[b.id] = nil }
            note("\(b.trigger.label): Hyper " + (down ? "on (⌃⌥⇧⌘)" : "off"))
            return
        case .tapHold(let tapShortcut, let hold):
            if down {
                engagePendingHolds()
                var pending = PendingTapHold(binding: b)
                let work = DispatchWorkItem { [weak self] in self?.engage(b.id) }
                pending.timer = work
                pendingTapHolds[b.id] = pending
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(tapHoldMs), execute: work)
            } else if let pending = pendingTapHolds.removeValue(forKey: b.id) {
                pending.timer?.cancel()
                if pending.engaged {
                    release(hold, bindingID: b.id)
                    note("\(b.trigger.label) released")
                } else {
                    player.tap(tapShortcut)
                    note("\(b.trigger.label) tapped: sent \(tapShortcut.label)")
                }
            }
            return
        case .layer(let id, let toggle):
            if toggle {
                if down {
                    if toggledLayers.contains(id) { toggledLayers.remove(id) } else { toggledLayers.insert(id) }
                }
            } else {
                momentaryLayers[b.id] = down ? id : nil
            }
            publishLayers()
            let name = profile.layer(id)?.name ?? "layer"
            let on = Set(momentaryLayers.values).union(toggledLayers).contains(id)
            note("\(b.trigger.label): \(name) " + (on ? "on" : "off"))
            return
        case .macro(let id):
            guard let macro = macros[id] else { return }
            if down { note("\(b.trigger.label): macro \"\(macro.name)\"") }
            switch b.mode {
            case .once:
                if down { _ = player.run(macro, mode: .once, count: 1) }
            case .repeatCount:
                if down { _ = player.run(macro, mode: .once, count: max(1, b.repeatCount)) }
            case .whileHeld:
                activeLoops[b.id]?.cancel()
                activeLoops[b.id] = down ? player.run(macro, mode: .loop, count: 0) : nil
            case .toggle:
                guard down else { return }
                if let run = activeLoops[b.id] {
                    run.cancel()
                    activeLoops[b.id] = nil
                } else {
                    activeLoops[b.id] = player.run(macro, mode: .loop, count: 0)
                }
            }
            return
        default:
            break
        }
        guard down else { return }
        note("\(b.trigger.label): \(b.action.title)")
        switch b.action {
        case .shortcut(let s):
            player.tap(s)
        case .text(let t):
            player.type(t)
        case .openApp(let path):
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: .init())
        case .openURL(let u):
            if let url = URL(string: u) { NSWorkspace.shared.open(url) }
        case .shell(let cmd):
            DispatchQueue.global().async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/bin/zsh")
                p.arguments = ["-lc", cmd]
                try? p.run()
            }
        default:
            break
        }
    }

    private func engagePendingHolds() {
        for id in Array(pendingTapHolds.keys) { engage(id) }
    }

    private func engage(_ id: UUID) {
        guard var pending = pendingTapHolds[id], !pending.engaged else { return }
        pending.timer?.cancel()
        pending.engaged = true
        pendingTapHolds[id] = pending
        guard case .tapHold(_, let hold) = pending.binding.action else { return }
        switch hold {
        case .modifiers(let m):
            heldModifiers[id] = m
            note("\(pending.binding.trigger.label) held: \(m.symbols) on")
        case .layer(let layerID):
            momentaryLayers[id] = layerID
            publishLayers()
            note("\(pending.binding.trigger.label) held: \(profile.layer(layerID)?.name ?? "layer") on")
        }
    }

    private func release(_ hold: HoldAction, bindingID: UUID) {
        switch hold {
        case .modifiers: heldModifiers[bindingID] = nil
        case .layer: momentaryLayers[bindingID] = nil; publishLayers()
        }
    }

    private func publishLayers() {
        let names = activeLayers.map { $0.name }
        if names != activeLayerNames { activeLayerNames = names }
    }

    private func stopAllLoops() {
        activeLoops.values.forEach { $0.cancel() }
        activeLoops = [:]
    }

    private func record(type: CGEventType, keyCode: UInt16, flags: CGEventFlags, isRepeat: Bool) {
        let step: MacroStep
        switch type {
        case .keyDown:
            guard !isRepeat else { return }
            step = .key(keyCode: keyCode, down: true)
        case .keyUp:
            step = .key(keyCode: keyCode, down: false)
        case .flagsChanged:
            guard let mask = MacroPlayer.flag(forModifier: keyCode) else { return }
            step = .key(keyCode: keyCode, down: flags.contains(mask))
        default:
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        if let last = lastRecordTime {
            let ms = recordDelays ? Int(((now - last) * 1000).rounded()) : 20
            if ms > 0 { recorded.append(.delay(ms: ms)) }
        }
        lastRecordTime = now
        recorded.append(step)
    }
}

/// Handle for a running macro.
final class MacroRun {
    private let lock = NSLock()
    private var cancelled = false
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }
    func cancel() { lock.lock(); cancelled = true; lock.unlock() }
}

/// Posts synthetic keystrokes on a background queue.
final class MacroPlayer {
    enum Mode { case once, loop }

    private let queue = DispatchQueue(label: "f75.macro.player")
    private let source = CGEventSource(stateID: .privateState)

    static func flag(forModifier code: UInt16) -> CGEventFlags? {
        switch code {
        case 0x37, 0x36: return .maskCommand
        case 0x38, 0x3C: return .maskShift
        case 0x3A, 0x3D: return .maskAlternate
        case 0x3B, 0x3E: return .maskControl
        case 0x3F: return .maskSecondaryFn
        default: return nil
        }
    }

    func run(_ macro: Macro, mode: Mode, count: Int) -> MacroRun {
        let handle = MacroRun()
        queue.async { [self] in
            var flags: CGEventFlags = []
            var held = Set<UInt16>()
            var iteration = 0
            outer: while !handle.isCancelled {
                for step in macro.steps {
                    if handle.isCancelled { break outer }
                    switch step {
                    case .key(let code, let down):
                        if let f = Self.flag(forModifier: code) {
                            if down { flags.insert(f) } else { flags.remove(f) }
                        }
                        post(code, down: down, flags: flags)
                        if down { held.insert(code) } else { held.remove(code) }
                    case .delay(let ms):
                        sleepCancellable(ms: ms, handle: handle)
                    case .text(let t):
                        typeText(t)
                    }
                }
                iteration += 1
                if mode == .once && iteration >= max(1, count) { break }
                if macro.steps.isEmpty { break }
                // Small gap between loops so a macro without delays cannot flood the system.
                sleepCancellable(ms: 10, handle: handle)
            }
            // Never leave keys stuck down.
            for code in held {
                if let f = Self.flag(forModifier: code) { flags.remove(f) }
                post(code, down: false, flags: flags)
            }
        }
        return handle
    }

    func tap(_ s: Shortcut) {
        queue.async { [self] in
            let f = s.modifiers.cgFlags
            post(s.keyCode, down: true, flags: f)
            usleep(8_000)
            post(s.keyCode, down: false, flags: f)
        }
    }

    func type(_ text: String) {
        queue.async { [self] in typeText(text) }
    }

    /// Runs work on the player's serial queue, after anything already queued.
    func enqueue(_ work: @escaping (MacroPlayer) -> Void) {
        queue.async { [self] in work(self) }
    }

    // Call these only from work passed to `enqueue`.

    func backspaceNow(_ count: Int) {
        for _ in 0..<max(0, count) {
            post(0x33, down: true, flags: [])
            post(0x33, down: false, flags: [])
            usleep(2_000)
        }
    }

    func typeNow(_ text: String) { typeText(text) }

    func tapNow(_ s: Shortcut) {
        let f = s.modifiers.cgFlags
        post(s.keyCode, down: true, flags: f)
        usleep(8_000)
        post(s.keyCode, down: false, flags: f)
    }

    private func typeText(_ text: String) {
        for ch in text {
            let units = Array(String(ch).utf16)
            for down in [true, false] {
                guard let e = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else { continue }
                units.withUnsafeBufferPointer { buf in
                    e.keyboardSetUnicodeString(stringLength: buf.count, unicodeString: buf.baseAddress)
                }
                e.setIntegerValueField(.eventSourceUserData, value: ActionEngine.ownEventTag)
                e.post(tap: .cgSessionEventTap)
            }
            usleep(4_000)
        }
    }

    private func post(_ code: UInt16, down: Bool, flags: CGEventFlags) {
        guard let e = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(code), keyDown: down) else { return }
        e.flags = flags
        e.setIntegerValueField(.eventSourceUserData, value: ActionEngine.ownEventTag)
        e.post(tap: .cgSessionEventTap)
    }

    private func sleepCancellable(ms: Int, handle: MacroRun) {
        var remaining = ms
        while remaining > 0 && !handle.isCancelled {
            let chunk = min(remaining, 20)
            usleep(useconds_t(chunk * 1000))
            remaining -= chunk
        }
    }
}
