import SwiftUI

struct TextExpansionView: View {
    @EnvironmentObject var store: ProfileStore
    @EnvironmentObject var engine: ActionEngine
    @State private var editing: TextExpansion?
    @State private var isNew = false
    @State private var confirmDelete: TextExpansion?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !engine.running { PermissionBanner() }

            HStack {
                Text("Text expansions").font(.headline)
                Spacer()
                Button {
                    isNew = true
                    editing = TextExpansion(abbreviation: "", expansion: "")
                } label: {
                    Label("Add expansion", systemImage: "plus")
                }
            }

            ExpansionStatus(count: store.expansions.filter(\.enabled).count)

            if store.expansions.isEmpty {
                VStack(spacing: 8) {
                    Text("No expansions yet").font(.title3.weight(.semibold))
                    Text("Add one, such as \"slm\" for \"salam\". Then type slm and a space anywhere.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(store.expansions) { e in
                        HStack(alignment: .firstTextBaseline) {
                            Toggle("", isOn: enabledBinding(e.id)).labelsHidden()
                            Text(e.abbreviation)
                                .font(.body.monospaced().weight(.medium))
                                .frame(width: 140, alignment: .leading)
                                .lineLimit(1)
                            Image(systemName: "arrow.right").foregroundStyle(.secondary)
                            Text(e.expansion)
                                .lineLimit(3)
                                .foregroundStyle(e.enabled ? .primary : .secondary)
                            Spacer()
                            Button("Edit") { isNew = false; editing = e }
                            Button {
                                confirmDelete = e
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .help("Delete expansion")
                            .accessibilityLabel("Delete expansion \(e.abbreviation)")
                        }
                        .padding(.vertical, 2)
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .amoledScrollBackground()
            }

            Text("Type an abbreviation, then a space, Return, Tab or punctuation, and it is replaced in any app, including ones that skip macOS's own Text Replacements. It only fires at the start of a word and matches case exactly. Password fields are excluded by macOS. Recent typing is kept in memory only to spot abbreviations, and is never saved.")
                .font(.callout)
                .foregroundStyle(.secondary)
                // Not fixedSize: when macOS works out the window's minimum size it squeezes the
                // page to almost no width, and a paragraph that can't shrink then asks for
                // thousands of points of height. That pushed the header and sidebar off screen.
                .lineLimit(2...6)

            if !store.expansions.isEmpty {
                ActionTestArea(hint: "Click in the box, type an abbreviation and a space, and watch it expand. The line below says what fired.")
            }
        }
        .padding(20)
        // Pause while the editor is open so typing an abbreviation into it doesn't expand.
        // Driven from this state rather than the sheet's onAppear/onDisappear, which macOS
        // doesn't always call; a missed call would leave expansion paused for good.
        .onChange(of: editing?.id) { id in engine.expansionsPaused = id != nil }
        .onDisappear { engine.expansionsPaused = false }
        .sheet(item: $editing) { e in
            ExpansionEditor(expansion: e, isNew: isNew, otherAbbreviations: store.expansions.filter { $0.id != e.id }.map(\.abbreviation)) { saved in
                store.update(saved)
            }
            .environmentObject(engine)
        }
        .confirmationDialog(
            "Delete \"\(confirmDelete?.abbreviation ?? "this expansion")\"?",
            isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let id = confirmDelete?.id { store.deleteExpansion(id) }
                confirmDelete = nil
            }
            Button("Cancel", role: .cancel) { confirmDelete = nil }
        } message: {
            Text("The abbreviation will stop expanding. Re-add it from the Add expansion button.")
        }
    }

    private func enabledBinding(_ id: UUID) -> Binding<Bool> {
        Binding(
            get: { store.expansions.first { $0.id == id }?.enabled ?? false },
            set: { on in
                guard var e = store.expansions.first(where: { $0.id == id }) else { return }
                e.enabled = on
                store.update(e)
            }
        )
    }
}

struct ExpansionEditor: View {
    @EnvironmentObject var engine: ActionEngine
    @Environment(\.dismiss) private var dismiss
    @State var expansion: TextExpansion
    let isNew: Bool
    let otherAbbreviations: [String]
    let onSave: (TextExpansion) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(isNew ? "New expansion" : "Edit expansion").font(.title2.weight(.semibold))

            Form {
                TextField("Abbreviation", text: $expansion.abbreviation, prompt: Text("slm"))
                    .font(.body.monospaced())
                TextField("Expands to", text: $expansion.expansion, prompt: Text("salam"), axis: .vertical)
                    .lineLimit(3...8)
                Toggle("Enabled", isOn: $expansion.enabled)
            }
            .formStyle(.grouped)
            .amoledScrollBackground()

            Text("Abbreviations match case exactly and can't contain spaces. Pick something you won't type by accident, like \"slm\" or \";sig\". The space or punctuation you type after it is kept.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                if let problem = validationProblem {
                    Text(problem).font(.callout).foregroundStyle(.orange)
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    onSave(expansion)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(validationProblem != nil)
            }
        }
        .padding(24)
        .frame(width: 520)
    }

    private var validationProblem: String? {
        if let p = TextExpansion.problem(with: expansion.abbreviation, others: otherAbbreviations) { return p }
        if expansion.expansion.isEmpty { return "Enter the text it expands to." }
        return nil
    }
}


/// One line saying whether expansion is actually working right now, and if not, why.
struct ExpansionStatus: View {
    @EnvironmentObject var engine: ActionEngine
    let count: Int

    var body: some View {
        let (icon, color, text): (String, Color, String) = {
            if !engine.running { return ("exclamationmark.triangle.fill", .orange, "Off: needs Input Monitoring and Accessibility (see above).") }
            if engine.expansionsPaused { return ("pause.circle.fill", .secondary, "Paused while the editor is open.") }
            if count == 0 { return ("circle", .secondary, "On, but no expansions are turned on yet.") }
            return ("checkmark.circle.fill", .green, "On: \(count) expansion\(count == 1 ? "" : "s") active in every app.")
        }()
        Label(text, systemImage: icon)
            .font(.callout)
            .foregroundStyle(color)
            .accessibilityElement(children: .combine)
    }
}
