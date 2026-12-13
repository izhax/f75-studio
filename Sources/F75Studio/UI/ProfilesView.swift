import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ProfilesView: View {
    @EnvironmentObject var store: ProfileStore
    @EnvironmentObject var keyboard: KeyboardService
    @State private var selectedID: UUID?
    @State private var ioError: String?
    @State private var confirmDelete: UUID?

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                ListHeader(
                    title: "Profiles",
                    addHelp: "New profile",
                    deleteHelp: selectedID == store.defaultProfileID ? "The default profile can't be deleted" : "Delete profile",
                    deleteDisabled: selectedID == nil || selectedID == store.defaultProfileID,
                    onAdd: { selectedID = store.addProfile(named: "Profile \(store.profiles.count + 1)").id },
                    onDelete: { confirmDelete = selectedID }
                ) {
                    Menu {
                        Button("Export profiles and macros...") { exportFile() }
                        Button("Import profiles and macros...") { importFile() }
                    } label: { Image(systemName: "square.and.arrow.up.on.square") }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Import or export")
                    .accessibilityLabel("Import or export")
                }

                List(selection: $selectedID) {
                    ForEach(store.profiles) { p in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name)
                                Text(subtitle(p)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if p.id == store.activeProfileID {
                                Text("Active").font(.caption.weight(.semibold)).foregroundStyle(Theme.signal)
                            }
                        }
                        .tag(p.id)
                        .contextMenu {
                            Button("Activate") { store.activate(p.id) }
                            Button("Delete...", role: .destructive) { confirmDelete = p.id }
                                .disabled(p.id == store.defaultProfileID)
                        }
                    }
                }
                .amoledScrollBackground()
            }
            .frame(minWidth: 250, idealWidth: 270, maxWidth: 320)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Card(title: "Switching") {
                        Toggle("Switch profiles automatically when I change apps", isOn: Binding(
                            get: { store.autoSwitch },
                            set: { store.autoSwitch = $0; store.save() }
                        ))
                        Text("Apps without their own profile use the default profile.")
                            .font(.callout).foregroundStyle(.secondary)
                        if let ioError { Text(ioError).foregroundStyle(.orange) }
                    }
                    if let id = selectedID, let profile = store.profiles.first(where: { $0.id == id }) {
                        ProfileDetail(profile: profile).id(id)
                    } else {
                        Text("Select a profile to edit it.").foregroundStyle(.secondary)
                    }
                }
                .padding(20)
            }
            .frame(minWidth: 440)
        }
        .onAppear { if selectedID == nil { selectedID = store.activeProfileID } }
        .confirmationDialog(
            "Delete \(store.profiles.first(where: { $0.id == confirmDelete })?.name ?? "this profile")?",
            isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let id = confirmDelete { store.deleteProfile(id); selectedID = nil }
                confirmDelete = nil
            }
            Button("Cancel", role: .cancel) { confirmDelete = nil }
        } message: {
            Text("Its remaps and actions are deleted. Anything you type now keeps no record of this layout.")
        }
    }

    private func subtitle(_ p: Profile) -> String {
        var parts: [String] = []
        if p.id == store.defaultProfileID { parts.append("Default") }
        if !p.apps.isEmpty { parts.append("\(p.apps.count) app\(p.apps.count == 1 ? "" : "s")") }
        parts.append("\(p.remaps.count) remaps, \(p.bindings.count) actions")
        return parts.joined(separator: ", ")
    }

    private func exportFile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "F75 Studio profiles.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try store.exportData().write(to: url, options: .atomic) } catch { ioError = error.localizedDescription }
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            if let note = try store.importData(Data(contentsOf: url)) { ioError = "Imported with notes: \(note)" } else { ioError = nil }
        } catch { ioError = error.localizedDescription }
    }
}

struct ProfileDetail: View {
    @EnvironmentObject var store: ProfileStore
    @EnvironmentObject var keyboard: KeyboardService
    @State var profile: Profile

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Card(title: "Profile") {
                TextField("Name", text: $profile.name)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { store.update(profile) }
                HStack {
                    Button("Activate now") { store.update(profile); store.activate(profile.id) }
                        .disabled(profile.id == store.activeProfileID)
                    Button("Make default") {
                        store.defaultProfileID = profile.id
                        store.save()
                    }
                    .disabled(profile.id == store.defaultProfileID)
                }
            }

            Card(title: "Apps") {
                if profile.apps.isEmpty {
                    Text("No apps. This profile only activates when you pick it.")
                        .foregroundStyle(.secondary)
                }
                ForEach(profile.apps, id: \.self) { bundleID in
                    HStack {
                        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                .resizable().frame(width: 20, height: 20)
                            Text(url.deletingPathExtension().lastPathComponent)
                        } else {
                            Text(bundleID)
                        }
                        Spacer()
                        Button("Remove") {
                            profile.apps.removeAll { $0 == bundleID }
                            store.update(profile)
                        }
                        .buttonStyle(.link)
                    }
                }
                Button("Add app...") { addApp() }
            }

            Card(title: "Lighting") {
                if let l = profile.lighting {
                    HStack {
                        if let c = l.color, Effect.named(l.settings.effect).supportsColor, !l.settings.colorful {
                            Circle().fill(c.color).frame(width: 14, height: 14)
                        }
                        Text("\(Effect.named(l.settings.effect).name), brightness \(l.settings.brightness)")
                        Spacer()
                        Button("Remove") { profile.lighting = nil; store.update(profile) }.buttonStyle(.link)
                    }
                    Text("Written to the keyboard when this profile activates, if the cable is connected.")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    Text("This profile leaves the lighting alone.").foregroundStyle(.secondary)
                }
                Button("Use the keyboard's current lighting") {
                    guard let snap = keyboard.snapshot else { return }
                    let s = snap.config.lighting()
                    guard !Effect.named(s.effect).isPerKey else { return }
                    profile.lighting = LightingPreset(settings: s, color: keyboard.screenColor(effect: s.effect))
                    store.update(profile)
                }
                .disabled(keyboard.snapshot == nil || keyboard.snapshot.map { Effect.named($0.config.effect).isPerKey } == true)
            }

            Card(title: "Contents") {
                Text("\(profile.remaps.count) Mac remaps and \(profile.bindings.count) actions. Edit them under Key mapping and Actions while this profile is active.")
                    .foregroundStyle(.secondary)
            }
        }
        .onDisappear {
            // Keep only the name edit; other fields may have changed elsewhere since this view loaded.
            if var latest = store.profiles.first(where: { $0.id == profile.id }), latest.name != profile.name {
                latest.name = profile.name
                store.update(latest)
            }
        }
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let id = Bundle(url: url)?.bundleIdentifier, !profile.apps.contains(id) {
                // An app belongs to one profile at a time.
                for other in store.profiles where other.id != profile.id && other.apps.contains(id) {
                    var o = other
                    o.apps.removeAll { $0 == id }
                    store.update(o)
                }
                profile.apps.append(id)
            }
        }
        store.update(profile)
    }
}
