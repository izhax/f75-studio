import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ActionsView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var store: ProfileStore
    @EnvironmentObject var engine: ActionEngine
    @EnvironmentObject var keyboard: KeyboardService
    @State private var editing: ActionBinding?
    @State private var isNew = false
    @State private var confirmDelete: ActionBinding?

    private var profile: Profile { store.activeProfile }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !engine.running { PermissionBanner() }

            HStack {
                Text("Actions in profile \"\(profile.name)\"").font(.headline)
                Spacer()
                Button {
                    isNew = true
                    editing = ActionBinding(trigger: .f75Key(57), action: .shortcut(Shortcut(keyCode: 0x31, modifiers: .command)))
                } label: {
                    Label("Add action", systemImage: "plus")
                }
            }

            if profile.bindings.isEmpty {
                VStack(spacing: 8) {
                    Text("No actions yet").font(.title3.weight(.semibold))
                    Text("Make a key launch an app, type text, send a shortcut, run a macro or act as a Hyper key.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(profile.bindings) { b in
                        HStack {
                            Toggle("", isOn: enabledBinding(b.id)).labelsHidden()
                            Text(b.trigger.label)
                                .font(.body.weight(.medium))
                                .frame(width: 170, alignment: .leading)
                            Image(systemName: "arrow.right").foregroundStyle(.secondary)
                            Text(title(for: b))
                            Spacer()
                            Button("Edit") { isNew = false; editing = b }
                            Button {
                                confirmDelete = b
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .help("Delete action")
                            .accessibilityLabel("Delete action for \(b.trigger.label)")
                        }
                        .padding(.vertical, 2)
                    }
                    .onDelete { offsets in
                        var p = profile
                        p.bindings.remove(atOffsets: offsets)
                        store.update(p)
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            .amoledScrollBackground()
            }

            Text("Up to 18 F75 keys can have actions per profile, and only the F75 triggers them. Behind the scenes they use F13 to F20 and the keypad keys, so a separate numpad would also trigger them. Shortcut actions work from any keyboard."
            )
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)

            if !profile.bindings.isEmpty { ActionTestArea() }
        }
        .padding(20)
        .sheet(item: $editing) { b in
            BindingEditor(binding: b, isNew: isNew) { saved in
                var p = profile
                if let i = p.bindings.firstIndex(where: { $0.id == saved.id }) {
                    p.bindings[i] = saved
                } else {
                    p.bindings.append(saved)
                }
                store.update(p)
            }
            .environmentObject(store)
        }
        .confirmationDialog(
            "Delete \(confirmDelete?.trigger.label ?? "this action")?",
            isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                var p = profile
                p.bindings.removeAll { $0.id == confirmDelete?.id }
                store.update(p)
                confirmDelete = nil
            }
            Button("Cancel", role: .cancel) { confirmDelete = nil }
        } message: {
            Text("The key will stop triggering this action. Re-add it from the Add action button.")
        }
    }

    private func title(for b: ActionBinding) -> String {
        if case .macro(let id) = b.action {
            let name = store.macro(id)?.name ?? "missing macro"
            return "Run \(name) (\(b.mode.title.lowercased()))"
        }
        return b.action.title
    }

    private func enabledBinding(_ id: UUID) -> Binding<Bool> {
        Binding(
            get: { profile.bindings.first { $0.id == id }?.enabled ?? false },
            set: { on in
                var p = profile
                if let i = p.bindings.firstIndex(where: { $0.id == id }) {
                    p.bindings[i].enabled = on
                    store.update(p)
                }
            }
        )
    }
}

struct PermissionBanner: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Card {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "lock.shield").font(.title2).foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Actions, layers and macros need two permissions").font(.headline)
                    Text("Turn on F75 Studio under Privacy & Security in both lists below. Lighting and key remaps don't need them.")
                        .foregroundStyle(.secondary)
                    HStack(spacing: 16) {
                        status("Input Monitoring", Permissions.canListen)
                        status("Accessibility", Permissions.canPost)
                    }
                    Text("Already on but still blocked? Each rebuild counts as a new app. Remove F75 Studio from both lists with the − button, reopen the app and allow it again.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack {
                        Button("Ask for permissions") { Permissions.request() }
                        Button("Open Input Monitoring") { Permissions.openSettings("Privacy_ListenEvent") }
                        Button("Open Accessibility") { Permissions.openSettings("Privacy_Accessibility") }
                        Button("Try again") { model.restartEngine() }
                    }
                }
            }
        }
        // Re-read the permission state while the banner is visible.
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in tick += 1 }
    }

    @State private var tick = 0

    private func status(_ name: String, _ allowed: Bool) -> some View {
        let _ = tick
        return Label(name + (allowed ? ": allowed" : ": not allowed"),
                     systemImage: allowed ? "checkmark.circle.fill" : "xmark.circle.fill")
            .foregroundStyle(allowed ? .green : .orange)
            .font(.callout)
    }
}

// MARK: - Editor

enum ActionChoice: String, CaseIterable, Identifiable {
    case tapHold = "Tap and hold"
    case layer = "Layer"
    case shortcut = "Send shortcut"
    case macro = "Run macro"
    case text = "Type text"
    case app = "Open app"
    case url = "Open website"
    case shell = "Run shell command"
    case hyper = "Hyper key"
    var id: String { rawValue }
}

struct BindingEditor: View {
    @EnvironmentObject var store: ProfileStore
    @Environment(\.dismiss) private var dismiss

    @State var binding: ActionBinding
    let isNew: Bool
    let onSave: (ActionBinding) -> Void

    @State private var useF75Key = true
    @State private var triggerUsage: UInt16 = 57
    @State private var triggerShortcut: Shortcut?
    @State private var choice: ActionChoice = .shortcut
    @State private var outShortcut: Shortcut?
    @State private var macroID: UUID?
    @State private var text = ""
    @State private var appPath = ""
    @State private var url = "https://"
    @State private var command = ""
    @State private var tapShortcut: Shortcut?
    @State private var holdUsesLayer = false
    @State private var holdMods: ModifierSet = .control
    @State private var holdLayerID: UUID?
    @State private var layerID: UUID?
    @State private var layerToggle = false

    init(binding: ActionBinding, isNew: Bool, onSave: @escaping (ActionBinding) -> Void) {
        _binding = State(initialValue: binding)
        self.isNew = isNew
        self.onSave = onSave
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(isNew ? "New action" : "Edit action").font(.title2.weight(.semibold))

            Form {
                Picker("Trigger", selection: $useF75Key) {
                    Text("A key on the F75").tag(true)
                    Text("A shortcut").tag(false)
                }
                .pickerStyle(.segmented)

                if useF75Key {
                    LabeledContent("Key") {
                        Text(F75Layout.key(forUsage: triggerUsage)?.label ?? "None").font(.body.weight(.semibold))
                    }
                } else {
                    LabeledContent("Shortcut") {
                        ShortcutRecorder(shortcut: $triggerShortcut)
                    }
                }

                Picker("Action", selection: $choice) {
                    ForEach(ActionChoice.allCases) { Text($0.rawValue).tag($0) }
                }

                switch choice {
                case .tapHold:
                    LabeledContent("On tap, send") { ShortcutRecorder(shortcut: $tapShortcut) }
                    Picker("On hold", selection: $holdUsesLayer) {
                        Text("Modifiers").tag(false)
                        Text("A layer").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if holdUsesLayer {
                        layerPicker(selection: $holdLayerID)
                    } else {
                        HStack {
                            modToggle("⌃", .control); modToggle("⌥", .option); modToggle("⇧", .shift); modToggle("⌘", .command)
                        }
                    }
                    Text("Example: Caps Lock taps as Escape and holds as Control. Change the hold time on the Keyboard screen.")
                        .font(.caption).foregroundStyle(.secondary)
                case .layer:
                    layerPicker(selection: $layerID)
                    Picker("Behavior", selection: $layerToggle) {
                        Text("On while held").tag(false)
                        Text("Press to toggle").tag(true)
                    }
                    .pickerStyle(.segmented)
                case .shortcut:
                    LabeledContent("Send") { ShortcutRecorder(shortcut: $outShortcut) }
                case .macro:
                    Picker("Macro", selection: $macroID) {
                        Text("Choose").tag(UUID?.none)
                        ForEach(store.macros) { Text($0.name).tag(Optional($0.id)) }
                    }
                    Picker("Playback", selection: $binding.mode) {
                        ForEach(PlayMode.allCases) { Text($0.title).tag($0) }
                    }
                    if binding.mode == .repeatCount {
                        Stepper("Times: \(binding.repeatCount)", value: $binding.repeatCount, in: 2...999)
                    }
                case .text:
                    TextField("Text to type", text: $text, axis: .vertical).lineLimit(2...5)
                case .app:
                    LabeledContent("App") {
                        HStack {
                            Text(appPath.isEmpty ? "None" : URL(fileURLWithPath: appPath).lastPathComponent)
                            Button("Choose...") { chooseApp() }
                        }
                    }
                case .url:
                    TextField("Address", text: $url)
                case .shell:
                    TextField("Command", text: $command)
                    Text("Runs in zsh with your login environment.").font(.caption).foregroundStyle(.secondary)
                case .hyper:
                    Text("While held, every other key gets Control, Option, Shift and Command added. Use it for app shortcuts that never clash.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .amoledScrollBackground()

            if useF75Key {
                Text("Pick the trigger key:").font(.callout)
                KeyboardCanvas(
                    disabled: { $0.isFn },
                    selected: F75Layout.key(forUsage: triggerUsage).map { Set([$0.id]) } ?? [],
                    onTap: { key in if let u = key.usage { triggerUsage = u } }
                )
                .frame(height: 190)
            }

            HStack {
                if let problem = validationProblem {
                    Text(problem).font(.callout).foregroundStyle(.orange)
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(validationProblem != nil)
            }
        }
        .padding(24)
        .frame(width: 620)
        .onAppear(perform: loadFields)
    }

    private func layerPicker(selection: Binding<UUID?>) -> some View {
        Picker("Layer", selection: selection) {
            Text("Choose").tag(UUID?.none)
            ForEach(store.activeProfile.layers) { Text($0.name).tag(Optional($0.id)) }
        }
    }

    private func modToggle(_ title: String, _ m: ModifierSet) -> some View {
        Toggle(title, isOn: Binding(
            get: { holdMods.contains(m) },
            set: { on in if on { holdMods.insert(m) } else { holdMods.remove(m) } }
        ))
        .toggleStyle(.button)
    }

    private var validationProblem: String? {
        if !useF75Key && triggerShortcut == nil { return "Record a trigger shortcut." }
        if choice == .tapHold && !useF75Key { return "Tap and hold needs an F75 key as its trigger." }
        if choice == .hyper && !useF75Key { return "Hyper needs an F75 key as its trigger." }
        switch choice {
        case .shortcut: return outShortcut == nil ? "Record the shortcut to send." : nil
        case .macro: return macroID == nil ? "Choose a macro. Create one under Macros first." : nil
        case .text: return text.isEmpty ? "Enter the text to type." : nil
        case .app: return appPath.isEmpty ? "Choose an app." : nil
        case .url: return URL(string: url)?.scheme == nil ? "Enter a full address." : nil
        case .shell: return command.isEmpty ? "Enter a command." : nil
        case .hyper: return nil
        case .tapHold:
            if tapShortcut == nil { return "Record what a tap sends." }
            if holdUsesLayer { return holdLayerID == nil ? "Choose a layer. Create one under Key mapping, Layers." : nil }
            return holdMods.isEmpty ? "Pick at least one hold modifier." : nil
        case .layer:
            return layerID == nil ? "Choose a layer. Create one under Key mapping, Layers." : nil
        }
    }

    private func loadFields() {
        switch binding.trigger {
        case .f75Key(let u): useF75Key = true; triggerUsage = u
        case .shortcut(let s): useF75Key = false; triggerShortcut = s
        }
        switch binding.action {
        case .shortcut(let s): choice = .shortcut; outShortcut = isNew ? nil : s
        case .macro(let id): choice = .macro; macroID = id
        case .text(let t): choice = .text; text = t
        case .openApp(let p): choice = .app; appPath = p
        case .openURL(let u): choice = .url; url = u
        case .shell(let c): choice = .shell; command = c
        case .hyper: choice = .hyper
        case .tapHold(let t, let h):
            choice = .tapHold
            tapShortcut = t
            switch h {
            case .modifiers(let m): holdUsesLayer = false; holdMods = m
            case .layer(let id): holdUsesLayer = true; holdLayerID = id
            }
        case .layer(let id, let toggle):
            choice = .layer; layerID = id; layerToggle = toggle
        }
    }

    private func save() {
        var b = binding
        if useF75Key {
            b.trigger = .f75Key(triggerUsage)
        } else if let s = triggerShortcut {
            b.trigger = .shortcut(s)
        }
        switch choice {
        case .shortcut: if let s = outShortcut { b.action = .shortcut(s) }
        case .macro: if let id = macroID { b.action = .macro(id) }
        case .text: b.action = .text(text)
        case .app: b.action = .openApp(appPath)
        case .url: b.action = .openURL(url)
        case .shell: b.action = .shell(command)
        case .hyper: b.action = .hyper
        case .tapHold:
            if let t = tapShortcut {
                b.action = .tapHold(tap: t, hold: holdUsesLayer ? .layer(holdLayerID ?? UUID()) : .modifiers(holdMods))
            }
        case .layer:
            if let id = layerID { b.action = .layer(id, toggle: layerToggle) }
        }
        onSave(b)
        dismiss()
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        if panel.runModal() == .OK, let u = panel.url { appPath = u.path }
    }
}

/// Click, then press a key combination to record it.
struct ShortcutRecorder: View {
    @Binding var shortcut: Shortcut?
    @State private var listening = false
    @State private var monitor: Any?

    var body: some View {
        Button(listening ? "Press keys..." : (shortcut?.label ?? "Record")) {
            listening ? stop() : start()
        }
        .onDisappear(perform: stop)
    }

    private func start() {
        listening = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            shortcut = Shortcut(keyCode: event.keyCode, modifiers: ModifierSet(nsFlags: event.modifierFlags))
            stop()
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        listening = false
    }
}


/// A place to try actions without leaving the app: type here and watch what the engine does.
struct ActionTestArea: View {
    @EnvironmentObject var engine: ActionEngine
    var hint = "Click in the box and use your keys. Taps type here, layers and modifiers apply here, and the line below says what fired."
    @State private var text = ""

    var body: some View {
        Card(title: "Try it here") {
            VStack(alignment: .leading, spacing: 10) {
                Text(hint)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                TextEditor(text: $text)
                    .font(.body.monospaced())
                    .frame(height: 80)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.12)))
                    .accessibilityLabel("Test area")
                HStack(spacing: 12) {
                    if engine.activeLayerNames.isEmpty {
                        Label("No layer on", systemImage: "square.3.layers.3d")
                            .foregroundStyle(.secondary)
                    } else {
                        Label("Holding: " + engine.activeLayerNames.joined(separator: ", "), systemImage: "square.3.layers.3d")
                            .fontWeight(.semibold)
                            .foregroundStyle(Theme.signal)
                    }
                    Divider().frame(height: 14)
                    Text(engine.lastFired.map { "Last: " + $0 } ?? "Nothing fired yet")
                        .foregroundStyle(engine.lastFired == nil ? .secondary : .primary)
                        .lineLimit(1)
                    Spacer()
                    Button("Clear") { text = "" }.disabled(text.isEmpty)
                }
                .font(.callout)
                .animation(.easeOut(duration: 0.15), value: engine.activeLayerNames)
            }
        }
    }
}
