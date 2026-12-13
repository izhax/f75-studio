import SwiftUI

enum RemapTarget: String, CaseIterable, Identifiable {
    case keyboard, mac, layers
    var id: String { rawValue }
    var title: String {
        switch self {
        case .keyboard: return "Keyboard memory"
        case .mac: return "This Mac"
        case .layers: return "Layers"
        }
    }
    var help: String {
        switch self {
        case .keyboard: return "Saved on the F75 itself. Requires the cable while you edit; the saved map works on any computer."
        case .mac: return "Applied by macOS to the F75 only. Supports Caps Lock and modifiers, follows the active profile, and needs F75 Studio running."
        case .layers: return "Extra key layouts that turn on while you hold or toggle a key. Part of the active profile."
        }
    }
}

struct KeysView: View {
    @EnvironmentObject var keyboard: KeyboardService
    @EnvironmentObject var store: ProfileStore
    @State private var target: RemapTarget = .keyboard

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Picker("Where remaps live", selection: $target) {
                ForEach(RemapTarget.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 420)
            .padding([.horizontal, .top], 20)

            Text(target.help)
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 20)
                .padding(.top, 6)

            if !keyboard.connected {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: "cable.connector.trianglebadge.exclamationmark")
                    Text("Key mapping is written to the F75 itself — connect the cable (switch to the middle position) to change it and take effect on the keyboard.")
                        .font(.callout.weight(.medium))
                    Spacer()
                }
                .foregroundStyle(.orange)
                .padding(.horizontal, 20)
                .padding(.top, 10)
            }

            switch target {
            case .keyboard: HardwareKeymapEditor()
            case .mac: MacRemapEditor()
            case .layers: LayersEditor()
            }
        }
    }
}

// MARK: - Keyboard memory

struct HardwareKeymapEditor: View {
    @EnvironmentObject var keyboard: KeyboardService
    @State private var layer: Layer = .base
    @State private var base: KeymapBank?
    @State private var fn: KeymapBank?
    @State private var selected: PhysicalKey?
    @State private var loadedFrom: DeviceSnapshot?
    @State private var localError: String?

    private var current: KeymapBank? { layer == .base ? base : fn }

    private var dirty: Bool {
        guard let snap = keyboard.snapshot, let base, let fn else { return false }
        return base != snap.baseMap || fn != snap.fnMap
    }

    var body: some View {
        if keyboard.snapshot == nil {
            NeedsCable(what: "key mapping")
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Picker("Layer", selection: $layer) {
                        ForEach(Layer.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 260)

                    KeyboardCanvas(
                        legend: legend,
                        marked: isChanged,
                        disabled: { $0.isProtected },
                        selected: selected.map { Set([$0.id]) } ?? [],
                        onTap: { selected = $0 }
                    )
                    .frame(maxWidth: KeyboardCanvas.maxDisplayWidth).frame(maxWidth: .infinity)

                    AdaptiveSide(sideWidth: 300, threshold: 1140) {
                        Card(title: selected.map { "\($0.label) on the \(layer.title.lowercased())" } ?? "Select a key") {
                            if let key = selected, let usage = key.usage, let m = key.matrix {
                                Text("Now: \(current?.action(at: m)?.label ?? "Unknown")")
                                    .foregroundStyle(.secondary)
                                TargetPicker(allowMouse: true) { action in
                                    setAction(action, matrix: m)
                                }
                                Button("Reset to \(KeyCatalog.name(forUsage: usage))") {
                                    setAction(.key(usage), matrix: m)
                                }
                                .buttonStyle(.link)
                            } else {
                                Text("Click a key above to choose what it does. F1 to F12 and Fn are reserved by the keyboard firmware.")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } side: {
                        VStack(spacing: 16) {
                            Card(title: "Presets") {
                                Button("Mac modifier order") { macModifiers() }
                                Text("Swaps Win and Alt so the key next to the space bar is Command.")
                                    .font(.callout).foregroundStyle(.secondary)
                            }
                            Card {
                                if let localError {
                                    Text(localError).font(.callout).foregroundStyle(.orange)
                                }
                                if dirty {
                                    HStack(spacing: 6) {
                                        Circle().fill(Theme.signal).frame(width: 6, height: 6)
                                        Text("Unsaved changes").font(.callout.weight(.medium)).foregroundStyle(Theme.signal)
                                    }
                                }
                                HStack {
                                    Button("Revert") { load() }.disabled(!dirty || keyboard.busy)
                                    Spacer()
                                    Button("Save to keyboard") {
                                        if let base, let fn { keyboard.applyKeymaps(base: base, fn: fn) }
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .disabled(!dirty || keyboard.busy)
                                }
                            }
                         }
                    }
                }
                .padding(20)
            }
            .onAppear(perform: load)
            .onChange(of: keyboard.snapshot) { _ in
                if loadedFrom != keyboard.snapshot { load() }
            }
        }
    }

    private func legend(_ key: PhysicalKey) -> String? {
        guard let m = key.matrix, let usage = key.usage, let action = current?.action(at: m) else { return nil }
        if layer == .base, action == .key(usage) { return nil }
        if case .raw = action { return nil }
        return action.label
    }

    private func isChanged(_ key: PhysicalKey) -> Bool {
        guard let m = key.matrix, let snap = keyboard.snapshot, let current else { return false }
        return current.action(at: m) != snap.keymap(layer).action(at: m)
    }

    private func setAction(_ action: KeyAction, matrix m: Int) {
        localError = nil
        do {
            if layer == .base {
                guard var b = base else { return }
                try b.set(action, at: m)
                base = b
            } else {
                guard var f = fn else { return }
                try f.set(action, at: m)
                fn = f
            }
        } catch {
            localError = error.localizedDescription
        }
    }

    private func macModifiers() {
        guard let win = matrixIndex(forUsage: 227), let alt = matrixIndex(forUsage: 226) else { return }
        layer = .base
        setAction(.key(226), matrix: win)   // Win key sends Option
        setAction(.key(227), matrix: alt)   // Alt key sends Command
    }

    private func load() {
        guard let snap = keyboard.snapshot else { return }
        loadedFrom = snap
        base = snap.baseMap
        fn = snap.fnMap
        localError = nil
        do { try snap.baseMap.validateANSI() } catch { localError = error.localizedDescription }
    }
}

// MARK: - Mac remaps

struct MacRemapEditor: View {
    @EnvironmentObject var store: ProfileStore
    @State private var selected: PhysicalKey?

    private var profile: Profile { store.activeProfile }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                KeyboardCanvas(
                    legend: { key in remap(for: key)?.targetLabel },
                    disabled: { $0.isFn },
                    selected: selected.map { Set([$0.id]) } ?? [],
                    onTap: { selected = $0 }
                )
                .frame(maxWidth: KeyboardCanvas.maxDisplayWidth).frame(maxWidth: .infinity)

                AdaptiveSide(sideWidth: 300, threshold: 1140) {
                    Card(title: selected.map { "\($0.label) in profile \"\(profile.name)\"" } ?? "Select a key") {
                        if let key = selected, let usage = key.usage {
                            if let r = remap(for: key) {
                                HStack {
                                    Text("Now: \(r.targetLabel)").foregroundStyle(.secondary)
                                    Spacer()
                                    Button("Remove remap") { removeRemap(from: usage) }
                                }
                            }
                            TargetPicker(allowMouse: false, allowAnyMedia: true) { action in
                                switch action {
                                case .key(let u): setRemap(from: usage, to: u, media: false)
                                case .media(let u): setRemap(from: usage, to: u, media: true)
                                default: break
                                }
                            }
                        } else {
                            Text("Click a key to remap it on this Mac. Changes apply right away.")
                                .foregroundStyle(.secondary)
                        }
                    }
                } side: {
                    Card(title: "Quick setups") {
                        Button("Caps Lock to Escape") { setRemap(from: 57, to: 41, media: false) }
                        Button("Mac modifier order") {
                            setRemap(from: 227, to: 226, media: false)
                            setRemap(from: 226, to: 227, media: false)
                        }
                        Button("Remove all remaps in this profile") {
                            var p = profile
                            p.remaps = []
                            store.update(p)
                        }
                        .disabled(profile.remaps.isEmpty)
                    }
                }
            }
            .padding(20)
        }
    }

    private func remap(for key: PhysicalKey) -> MacRemap? {
        guard let u = key.usage else { return nil }
        return profile.remaps.first { $0.fromUsage == u }
    }

    private func setRemap(from: UInt16, to: UInt16, media: Bool) {
        var p = profile
        p.remaps.removeAll { $0.fromUsage == from }
        if media || from != to {
            p.remaps.append(MacRemap(fromUsage: from, toUsage: to, toMedia: media))
        }
        store.update(p)
    }

    private func removeRemap(from: UInt16) {
        var p = profile
        p.remaps.removeAll { $0.fromUsage == from }
        store.update(p)
    }
}

// MARK: - Target picker

struct TargetPicker: View {
    var allowMouse: Bool
    /// Mac remaps can send any consumer key; the keyboard firmware only accepts its own list.
    var allowAnyMedia = false
    var onPick: (KeyAction) -> Void

    @State private var kind = "Keys"
    @State private var group = "Letters"

    private var kinds: [String] { allowMouse ? ["Keys", "Media", "Mouse"] : ["Keys", "Media"] }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Type", selection: $kind) {
                ForEach(kinds, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch kind {
            case "Media":
                grid(MediaKey.hardware.map { ($0.name, KeyAction.media($0.usage)) })
            case "Mouse":
                grid((1...5).map { (KeyAction.mouse(UInt8($0)).label, KeyAction.mouse(UInt8($0))) })
            default:
                Picker("Group", selection: $group) {
                    ForEach(KeyCatalog.groups, id: \.self) { Text($0).tag($0) }
                }
                grid(KeyCatalog.all.filter { $0.group == group }.map { ($0.name, KeyAction.key($0.usage)) })
            }
        }
    }

    private func grid(_ items: [(String, KeyAction)]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 6)], spacing: 6) {
            ForEach(items.indices, id: \.self) { i in
                Button(items[i].0) { onPick(items[i].1) }
                    .controlSize(.small)
                    .frame(maxWidth: .infinity)
            }
        }
    }
}
