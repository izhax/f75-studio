import SwiftUI

struct MacrosView: View {
    @EnvironmentObject var store: ProfileStore
    @EnvironmentObject var engine: ActionEngine
    @State private var selectedID: UUID?
    @State private var confirmDelete: Macro?

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                ListHeader(
                    title: "Macros",
                    addHelp: "New macro",
                    deleteHelp: "Delete macro",
                    deleteDisabled: selectedID == nil,
                    onAdd: {
                        let m = Macro(name: "Macro \(store.macros.count + 1)")
                        store.update(m)
                        selectedID = m.id
                    },
                    onDelete: { confirmDelete = selectedID.flatMap { store.macro($0) } }
                )
                List(selection: $selectedID) {
                    ForEach(store.macros) { m in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.name)
                            Text("\(m.steps.count) steps").font(.caption).foregroundStyle(.secondary)
                        }
                        .tag(m.id)
                        .contextMenu {
                            Button("Delete...", role: .destructive) { confirmDelete = m }
                        }
                    }
                }
                .amoledScrollBackground()
            }
            .frame(minWidth: 250, idealWidth: 270, maxWidth: 320)

            Group {
                if let id = selectedID, let macro = store.macro(id) {
                    MacroEditor(macro: macro)
                        .id(id)
                } else {
                    VStack(spacing: 8) {
                        Text("No macro selected").font(.title3.weight(.semibold))
                        Text("Click New to add a macro, then record keystrokes or build the steps by hand. Bind it to a key under Actions.")
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 380)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(minWidth: 420)
        }
        .confirmationDialog(
            "Delete \"\(confirmDelete?.name ?? "this macro")\"?",
            isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let id = confirmDelete?.id {
                    store.deleteMacro(id)
                    if selectedID == id { selectedID = nil }
                }
                confirmDelete = nil
            }
            Button("Cancel", role: .cancel) { confirmDelete = nil }
        } message: {
            Text(usageNote(confirmDelete))
        }
    }

    private func usageNote(_ m: Macro?) -> String {
        guard let m else { return "" }
        let uses = store.profiles.reduce(0) { n, p in
            n + p.bindings.filter { if case .macro(let id) = $0.action { return id == m.id }; return false }.count
        }
        return uses == 0 ? "This can't be undone."
            : "\(uses) action\(uses == 1 ? "" : "s") using it will be removed too. This can't be undone."
    }
}

struct MacroEditor: View {
    @EnvironmentObject var store: ProfileStore
    @EnvironmentObject var engine: ActionEngine
    @State var macro: Macro
    @State private var countdown: Int?
    @State private var newDelay = 50
    @State private var newText = ""
    @State private var newKey: UInt16 = 0x00
    @State private var confirmRecord = false
    @State private var confirmClear = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                TextField("Name", text: $macro.name)
                    .textFieldStyle(.roundedBorder)
                    .font(.title3)
                    .onSubmit(save)
                Spacer()
                if let countdown {
                    Text("Playing in \(countdown)...").foregroundStyle(.secondary)
                }
                Button("Test") { testPlay() }
                    .disabled(macro.steps.isEmpty || countdown != nil || !engine.running)
            }

            Card {
                HStack {
                    if engine.recording {
                        Button {
                            engine.stopRecording()
                        } label: {
                            Label("Stop recording", systemImage: "stop.circle.fill")
                        }
                        .tint(.red)
                        .buttonStyle(.borderedProminent)
                        Text("Type the keystrokes now. They are captured, not sent to apps.")
                            .foregroundStyle(.secondary)
                    } else {
                        Button {
                            if macro.steps.isEmpty {
                                engine.startRecording { steps in
                                    macro.steps.append(contentsOf: steps)
                                    save()
                                }
                            } else {
                                confirmRecord = true
                            }
                        } label: {
                            Label("Record", systemImage: "record.circle")
                        }
                        .disabled(!engine.running)
                        Toggle("Keep real timing", isOn: $engine.recordDelays)
                        Spacer()
                        if !engine.running {
                            Text("Needs permissions, see Actions.").font(.callout).foregroundStyle(.orange)
                        }
                    }
                }
            }

            List {
                ForEach(Array(macro.steps.enumerated()), id: \.offset) { i, step in
                    HStack {
                        Text("\(i + 1)").monospacedDigit().foregroundStyle(.secondary).frame(width: 28, alignment: .trailing)
                        stepRow(step, index: i)
                    }
                }
                .onDelete { offsets in macro.steps.remove(atOffsets: offsets); save() }
                .onMove { from, to in macro.steps.move(fromOffsets: from, toOffset: to); save() }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
            .amoledScrollBackground()

            Card(title: "Add step") {
                HStack {
                    Picker("Key", selection: $newKey) {
                        ForEach(KeyCatalog.all.filter { $0.macKeyCode != nil }) { k in
                            Text(k.name).tag(k.macKeyCode!)
                        }
                    }
                    .frame(width: 200)
                    Button("Tap") {
                        macro.steps += [.key(keyCode: newKey, down: true), .delay(ms: 20), .key(keyCode: newKey, down: false)]
                        save()
                    }
                    Button("Press") { macro.steps.append(.key(keyCode: newKey, down: true)); save() }
                    Button("Release") { macro.steps.append(.key(keyCode: newKey, down: false)); save() }
                }
                HStack {
                    Stepper("Wait \(newDelay) ms", value: $newDelay, in: 1...60_000, step: 10)
                    Button("Add wait") { macro.steps.append(.delay(ms: newDelay)); save() }
                    Spacer()
                    TextField("Text", text: $newText).frame(width: 160)
                    Button("Add text") {
                        guard !newText.isEmpty else { return }
                        macro.steps.append(.text(newText))
                        newText = ""
                        save()
                    }
                }
                Button("Clear all steps", role: .destructive) { confirmClear = true }
                    .disabled(macro.steps.isEmpty)
            }
        }
        .padding(20)
        .onDisappear(perform: save)
        .confirmationDialog(
            "Replace the recorded steps?",
            isPresented: $confirmRecord
        ) {
            Button("Replace steps", role: .destructive) {
                macro.steps = []
                save()
                engine.startRecording { steps in
                    macro.steps.append(contentsOf: steps)
                    save()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Recording starts and the current steps are discarded. The fresh take replaces them.")
        }
        .confirmationDialog(
            "Clear all steps?",
            isPresented: $confirmClear
        ) {
            Button("Clear all", role: .destructive) { macro.steps = []; save() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This erases the steps from \"\(macro.name)\". You can re-record or build the steps again.")
        }
    }

    @ViewBuilder
    private func stepRow(_ step: MacroStep, index: Int) -> some View {
        switch step {
        case .delay(let ms):
            Image(systemName: "timer").foregroundStyle(.secondary)
            Stepper("Wait \(ms) ms", value: Binding(
                get: { ms },
                set: { v in macro.steps[index] = .delay(ms: v); save() }
            ), in: 1...60_000, step: 10)
        case .key(_, let down):
            Image(systemName: down ? "arrow.down.circle" : "arrow.up.circle")
                .foregroundStyle(down ? Theme.signal : .secondary)
            Text(step.label)
        case .text:
            Image(systemName: "text.cursor").foregroundStyle(.secondary)
            Text(step.label)
        }
    }

    private func save() {
        // A delete while this editor is open also triggers onDisappear; do not resurrect the macro.
        guard store.macro(macro.id) != nil else { return }
        store.update(macro)
    }

    private func testPlay() {
        save()
        countdown = 3
        func tick() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                guard let c = countdown else { return }
                if c <= 1 {
                    countdown = nil
                    engine.play(macro)
                } else {
                    countdown = c - 1
                    tick()
                }
            }
        }
        tick()
    }
}
