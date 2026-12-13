import SwiftUI
import AppKit

/// Software layers: while a layer is on, keys send different outputs. Turn layers on with a
/// "Layer" or "Tap and hold" action under Actions.
struct LayersEditor: View {
    @EnvironmentObject var store: ProfileStore
    @EnvironmentObject var engine: ActionEngine
    @State private var layerID: UUID?
    @State private var selected: PhysicalKey?
    @State private var outKey: UInt16 = 0x7B
    @State private var outMods: ModifierSet = []
    @State private var confirmDelete: SoftLayer? = nil

    private var profile: Profile { store.activeProfile }
    private var layer: SoftLayer? { layerID.flatMap { profile.layer($0) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Picker("Layer", selection: $layerID) {
                        if profile.layers.isEmpty { Text("No layers").tag(UUID?.none) }
                        ForEach(profile.layers) { Text($0.name).tag(Optional($0.id)) }
                    }
                    .frame(width: 240)
                    Button {
                        var p = profile
                        let l = SoftLayer(name: "Layer \(p.layers.count + 1)")
                        p.layers.append(l)
                        store.update(p)
                        layerID = l.id
                    } label: { Label("New layer", systemImage: "plus") }
                    if let layer {
                        Button("Rename") { rename(layer) }
                        Button("Delete", role: .destructive) { confirmDelete = layer }
                    }
                    Spacer()
                    if !engine.activeLayerNames.isEmpty {
                        Text("On now: " + engine.activeLayerNames.joined(separator: ", "))
                            .font(.callout).foregroundStyle(Theme.signal)
                    }
                }

                KeyboardCanvas(
                    legend: { key in macCode(key).flatMap { layer?.output(for: $0)?.label } },
                    disabled: { $0.isFn || layer == nil },
                    selected: selected.map { Set([$0.id]) } ?? [],
                    onTap: { key in
                        selected = key
                        if let code = macCode(key), let out = layer?.output(for: code) {
                            outKey = out.keyCode
                            outMods = out.modifiers
                        }
                    }
                )
                .frame(maxWidth: KeyboardCanvas.maxDisplayWidth).frame(maxWidth: .infinity)

                AdaptiveSide(sideWidth: 300, threshold: 1140) {
                    Card(title: selected.map { "\($0.label) on \(layer?.name ?? "this layer")" } ?? "Select a key") {
                        if let key = selected, let code = macCode(key), layer != nil {
                            Picker("Sends", selection: $outKey) {
                                ForEach(KeyCatalog.groups, id: \.self) { g in
                                    Section(g) {
                                        ForEach(KeyCatalog.all.filter { $0.group == g && $0.macKeyCode != nil }) { k in
                                            Text(k.name).tag(k.macKeyCode!)
                                        }
                                    }
                                }
                            }
                            HStack {
                                modToggle("⌃ Control", .control)
                                modToggle("⌥ Option", .option)
                                modToggle("⇧ Shift", .shift)
                                modToggle("⌘ Command", .command)
                            }
                            HStack {
                                Button("Set") { set(code, Shortcut(keyCode: outKey, modifiers: outMods)) }
                                    .buttonStyle(.borderedProminent)
                                if layer?.output(for: code) != nil {
                                    Button("Clear") { set(code, nil) }
                                }
                            }
                        } else if layer == nil {
                            Text("Create a layer, then click keys to give them new outputs.")
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Click a key to choose what it sends while this layer is on. Unset keys work as normal.")
                                .foregroundStyle(.secondary)
                        }
                    }
                } side: {
                    Card(title: "Turning layers on") {
                        Text("Add an action under Actions: \"Layer\" holds or toggles it, \"Tap and hold\" turns it on while a key is held and sends something else on tap.")
                            .foregroundStyle(.secondary)
                        Button("Arrow keys on I J K L") { presetArrows() }
                            .disabled(layer == nil)
                    }
                }
            }
            .padding(20)
        }
        .onAppear { if layerID == nil { layerID = profile.layers.first?.id } }
        .confirmationDialog(
            "Delete layer \"\(confirmDelete?.name ?? "")\"?",
            isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })
        ) {
            Button("Delete", role: .destructive) {
                if let id = confirmDelete?.id { store.deleteLayer(id, from: profile.id) }
                confirmDelete = nil
                layerID = profile.layers.first?.id
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its per-key outputs and this layer's use in any actions are removed.")
        }
    }

    private func macCode(_ key: PhysicalKey) -> UInt16? {
        key.usage.flatMap { KeyCatalog.macKeyCode(forUsage: $0) }
    }

    private func modToggle(_ title: String, _ m: ModifierSet) -> some View {
        Toggle(title, isOn: Binding(
            get: { outMods.contains(m) },
            set: { on in if on { outMods.insert(m) } else { outMods.remove(m) } }
        ))
        .toggleStyle(.button)
        .controlSize(.small)
    }

    private func set(_ code: UInt16, _ out: Shortcut?) {
        var p = profile
        guard let id = layerID, let i = p.layers.firstIndex(where: { $0.id == id }) else { return }
        p.layers[i].keys.removeAll { $0.fromKeyCode == code }
        if let out { p.layers[i].keys.append(LayerKey(fromKeyCode: code, output: out)) }
        store.update(p)
    }

    private func presetArrows() {
        // I, J, K, L to Up, Left, Down, Right
        let pairs: [(UInt16, UInt16)] = [(0x22, 0x7E), (0x26, 0x7B), (0x28, 0x7D), (0x25, 0x7C)]
        for (from, to) in pairs { set(from, Shortcut(keyCode: to, modifiers: [])) }
    }

    private func rename(_ layer: SoftLayer) {
        let alert = NSAlert()
        alert.messageText = "Rename layer"
        let field = NSTextField(string: layer.name)
        field.frame = NSRect(x: 0, y: 0, width: 240, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty else { return }
        var p = profile
        if let i = p.layers.firstIndex(where: { $0.id == layer.id }) {
            p.layers[i].name = field.stringValue
            store.update(p)
        }
    }
}
