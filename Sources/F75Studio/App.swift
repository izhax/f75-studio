import SwiftUI
import AppKit

@MainActor
final class AppModel: ObservableObject {
    let keyboard = KeyboardService()
    let store = ProfileStore()
    let engine = ActionEngine()
    let remapper = MacRemapper()
    let heatmap = HeatmapStore()
    let battery = BatteryMonitor()

    @Published var permissionsGranted = Permissions.allGranted
    private var permissionTimer: Timer?

    init() {
        engine.heatmap = heatmap
        store.onActiveProfileChange = { [weak self] profile in
            self?.applyProfile(profile, includeLighting: true)
        }
        startEngineIfPossible()
        applyProfile(store.activeProfile, includeLighting: false)

        // Pick up permissions granted while the app is running.
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkPermissions() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [remapper = self.remapper, heatmap = self.heatmap] _ in
            // Leave the keyboard working normally when the app is not running.
            remapper.clear(wait: true)
            heatmap.save()
        }
        // Text expansion forgets recent typing whenever another app (or this one) comes to the front.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.engine.resetTypingBuffer() }
        }
        NotificationCenter.default.addObserver(forName: .f75ConnectionChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.applyProfile(self.store.activeProfile, includeLighting: false)
            }
        }
    }

    private func checkPermissions() {
        let granted = Permissions.allGranted
        if granted != permissionsGranted {
            permissionsGranted = granted
            if granted { startEngineIfPossible() }
        }
    }

    func startEngineIfPossible() {
        if engine.start() {
            applyProfile(store.activeProfile, includeLighting: false)
        }
    }

    func restartEngine() {
        engine.stop()
        startEngineIfPossible()
    }

    /// Last thing that actually reconfigured the engine. Comparing these keeps name-only edits
    /// (renaming, adding apps) and unrelated profile edits from tearing down held layers,
    /// tap-holds or repeat loops mid-use.
    private var lastMaterial: (id: UUID, remaps: [MacRemap], bindings: [ActionBinding], layers: [SoftLayer], lighting: LightingPreset?)?
    private var lastMacros: [Macro] = []
    private var lastExpansions: [TextExpansion]?

    func applyProfile(_ profile: Profile, includeLighting: Bool) {
        // Expansions are global and set on their own, so editing them never tears down held layers.
        if lastExpansions != store.expansions {
            lastExpansions = store.expansions
            engine.setExpansions(store.expansions)
        }
        if lastMaterial?.id == profile.id
            && lastMaterial?.remaps == profile.remaps
            && lastMaterial?.bindings == profile.bindings
            && lastMaterial?.layers == profile.layers
            && lastMaterial?.lighting == profile.lighting
            && lastMacros == store.macros {
            // Nothing material changed; only the lighting sweep below applies this path.
        } else {
            lastMaterial = (profile.id, profile.remaps, profile.bindings, profile.layers, profile.lighting)
            lastMacros = store.macros
            let slots = engine.configure(profile: profile, macros: store.macros)
            // F75-key actions only get their trigger route when the engine can actually catch them,
            // otherwise those keys would go dead.
            remapper.apply(remaps: profile.remaps, triggers: engine.running ? slots : [])
        }

        guard includeLighting, let preset = profile.lighting,
              keyboard.connected, !keyboard.busy, let snap = keyboard.snapshot else { return }
        let sameSettings = snap.config.lighting() == preset.settings
        let sameColor = preset.color == nil || keyboard.screenColor(effect: preset.settings.effect) == preset.color
        if !(sameSettings && sameColor) {
            keyboard.applyLighting(preset.settings, color: preset.color, note: "profile \(profile.name)")
        }
    }
}

@main
struct F75StudioApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("F75 Studio", id: "main") {
            ContentView()
                .environmentObject(model)
                .environmentObject(model.keyboard)
                .environmentObject(model.store)
                .environmentObject(model.engine)
                .environmentObject(model.heatmap)
                .environmentObject(model.battery)
                .frame(minWidth: 1000, minHeight: 660)
        }
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }

        MenuBarExtra("F75 Studio", systemImage: "keyboard") {
            MenuBarContent()
                .environmentObject(model)
                .environmentObject(model.keyboard)
                .environmentObject(model.store)
        }
    }
}

struct MenuBarContent: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var keyboard: KeyboardService
    @EnvironmentObject var store: ProfileStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(keyboard.connected ? "F75 connected" : "F75 not connected by cable")
        if let pct = model.battery.percent { Text("Battery \(pct)%") }
        Divider()
        Menu("Profile: \(store.activeProfile.name)") {
            ForEach(store.profiles) { p in
                Button((p.id == store.activeProfileID ? "✓ " : "") + p.name) { store.activate(p.id) }
            }
        }
        if let snap = keyboard.snapshot {
            let current = snap.config.lighting()
            Menu("Effect: \(Effect.named(current.effect).name)") {
                ForEach(Effect.all.filter { !$0.isPerKey }) { e in
                    Button(e.name) {
                        // Each effect keeps its own brightness and speed on the keyboard.
                        keyboard.applyLighting(snap.config.with(effectID: e.id), color: nil)
                    }
                }
            }
            if Effect.named(current.effect).hasParameters {
                Button("Brighter") {
                    var s = current; s.brightness = min(9, s.brightness + 1); keyboard.applyLighting(s, color: nil)
                }.disabled(current.brightness >= 9 || keyboard.busy)
                Button("Dimmer") {
                    var s = current; s.brightness = max(0, s.brightness - 1); keyboard.applyLighting(s, color: nil)
                }.disabled(current.brightness <= 0 || keyboard.busy)
            }
        }
        Divider()
        Button("Open F75 Studio") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button("Quit") {
            NSApp.terminate(nil)
        }
    }
}

extension ConfigBank {
    /// The stored parameters of an effect that is not currently selected.
    func with(effectID e: Int) -> LightingSettings {
        var copy = self
        copy.bytes[10] = UInt8(e)
        return copy.lighting()
    }
}
