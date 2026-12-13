import SwiftUI
import AppKit

struct DeviceView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var keyboard: KeyboardService
    @EnvironmentObject var engine: ActionEngine
    @EnvironmentObject var battery: BatteryMonitor
    @State private var sleep = 300
    @State private var confirmRestore: DeviceBackup?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Card(title: "Connection") {
                    LabeledContent("Status", value: keyboard.accessBlocked ? "Found, but macOS is blocking access" : keyboard.connected ? "Connected by cable" : "Not connected by cable")
                    if keyboard.accessBlocked { AccessBlockedView(compact: true) }
                    LabeledContent("Model", value: keyboard.identity == nil ? "Unknown" : "AULA F75, ANSI")
                    if let id = keyboard.identity {
                        LabeledContent("Model identity", value: hexString(id))
                    }
                    if let hint = keyboard.connectionHint {
                        Text(hint).foregroundStyle(.orange)
                    }
                    LabeledContent("Battery", value: battery.percent.map { "\($0)%" } ?? "Not reported")
                    Button("Reload from keyboard") { keyboard.reload() }
                        .disabled(!keyboard.connected || keyboard.busy)
                }

                OnKeyboardCard()

                if let snap = keyboard.snapshot {
                    Card(title: "Power") {
                        Picker("Sleep after", selection: $sleep) {
                            ForEach(F75.sleepChoices, id: \.self) { s in
                                Text(s == 0 ? "Never" : (s < 60 ? "\(s) seconds" : "\(s / 60) min\(s % 60 == 0 ? "" : " \(s % 60) s")")).tag(s)
                            }
                        }
                        .frame(width: 280)
                        HStack {
                            Spacer()
                            Button("Save to keyboard") { keyboard.applySleep(sleep) }
                                .disabled(sleep == snap.config.sleepSeconds || keyboard.busy)
                        }
                    }
                    .onAppear { sleep = F75.sleepChoices.contains(snap.config.sleepSeconds) ? snap.config.sleepSeconds : 300 }
                    .onChange(of: keyboard.snapshot) { _ in
                        guard let snap = keyboard.snapshot else { return }
                        sleep = F75.sleepChoices.contains(snap.config.sleepSeconds) ? snap.config.sleepSeconds : 300
                    }
                }

                Card(title: "Debounce and polling rate") {
                    Text("Not available yet. These settings have not been decoded for the F75's USB protocol, and guessing would risk writing the wrong bytes. They stay at the keyboard's current values.")
                        .foregroundStyle(.secondary)
                }

                Card(title: "Backups") {
                    Text("A full backup is saved automatically before every change. Restoring writes lighting, colors and key maps back. Key maps are skipped if they would disable a key or touch the firmware's control keys.")
                        .font(.callout).foregroundStyle(.secondary)
                    HStack {
                        Button("Back up now") { keyboard.createBackup(note: "Manual backup") }
                            .disabled(keyboard.snapshot == nil || keyboard.busy)
                        Button("Show in Finder") { NSWorkspace.shared.open(AppPaths.backups) }
                    }
                    if keyboard.backups.isEmpty {
                        Text("No backups yet.").foregroundStyle(.secondary)
                    } else {
                        ForEach(keyboard.backups.prefix(12)) { b in
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(b.date.formatted(date: .abbreviated, time: .standard))
                                    Text(b.note).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Restore") { confirmRestore = b }
                                    .disabled(keyboard.snapshot == nil || keyboard.busy)
                                Button {
                                    keyboard.deleteBackup(b)
                                } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                }

                Card(title: "Factory reset") {
                    Text("Hold Fn and Esc together for about five seconds to return the keyboard to factory settings.")
                        .foregroundStyle(.secondary)
                    Text("If a write from this app ever leaves the keyboard in a bad state, restore a backup or do a factory reset.")
                        .font(.callout).foregroundStyle(.secondary)
                }

                Card(title: "Actions engine") {
                    LabeledContent("Input Monitoring", value: Permissions.canListen ? "Allowed" : "Not allowed")
                    LabeledContent("Accessibility", value: Permissions.canPost ? "Allowed" : "Not allowed")
                    LabeledContent("Engine", value: engine.running ? "Running" : "Stopped")
                    LabeledContent("Tap and hold time") {
                        HStack {
                            Slider(value: Binding(get: { Double(engine.tapHoldMs) }, set: { engine.tapHoldMs = Int($0) }), in: 120...400, step: 10)
                            Text("\(engine.tapHoldMs) ms").monospacedDigit().frame(width: 60, alignment: .trailing)
                        }
                    }
                    .frame(maxWidth: 420)
                    HStack {
                        Button("Ask for permissions") { Permissions.request() }
                        Button("Restart engine") { model.restartEngine() }
                    }
                    Text("After rebuilding the app, macOS may treat it as new. If actions stop working, remove F75 Studio from both lists and add it again.")
                        .font(.callout).foregroundStyle(.secondary)
                }

                Card(title: "Diagnostics") {
                    Button("Copy keyboard data") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(keyboard.diagnostics(), forType: .string)
                        keyboard.message = "Keyboard data copied."
                    }
                    .disabled(keyboard.snapshot == nil)
                }
            }
            .padding(20)
            .frame(maxWidth: 720, alignment: .leading)
        }
        .confirmationDialog(
            "Restore this backup?",
            isPresented: Binding(get: { confirmRestore != nil }, set: { if !$0 { confirmRestore = nil } }),
            presenting: confirmRestore
        ) { b in
            Button("Restore") { keyboard.restore(b) }
            Button("Cancel", role: .cancel) {}
        } message: { b in
            Text("Writes the settings saved on \(b.date.formatted(date: .abbreviated, time: .shortened)) back to the keyboard. Your current settings are backed up first.")
        }
    }
}
