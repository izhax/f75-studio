import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case lighting, keys, actions, macros, expansions, profiles, insights, device
    var id: String { rawValue }

    var title: String {
        switch self {
        case .lighting: return "Lighting"
        case .keys: return "Key mapping"
        case .actions: return "Actions"
        case .macros: return "Macros"
        case .expansions: return "Text expansion"
        case .profiles: return "Profiles"
        case .insights: return "Insights"
        case .device: return "Keyboard"
        }
    }

    var icon: String {
        switch self {
        case .lighting: return "light.max"
        case .keys: return "keyboard"
        case .actions: return "bolt"
        case .macros: return "record.circle"
        case .expansions: return "text.badge.plus"
        case .profiles: return "square.stack"
        case .insights: return "chart.bar.xaxis"
        case .device: return "cable.connector"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var keyboard: KeyboardService
    @EnvironmentObject var store: ProfileStore
    @AppStorage("onboardingSeen") private var onboardingSeen = false
    @State private var section: AppSection? = .lighting

    var body: some View {
        NavigationSplitView {
            List(AppSection.allCases, selection: $section) { s in
                Label(s.title, systemImage: s.icon).tag(s)
            }
            .amoledScrollBackground()
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
            .safeAreaInset(edge: .bottom) { ConnectionBadge().padding(12) }
        } detail: {
            VStack(spacing: 0) {
                OnboardingBanner(onDismiss: { onboardingSeen = true })
                    .opacity(onboardingSeen ? 0 : 1)
                    .allowsHitTesting(!onboardingSeen)
                    .transition(.opacity)
                Group {
                    switch section ?? .lighting {
                    case .lighting: LightingView()
                    case .keys: KeysView()
                    case .actions: ActionsView()
                    case .macros: MacrosView()
                    case .expansions: TextExpansionView()
                    case .profiles: ProfilesView()
                    case .insights: InsightsView()
                    case .device: DeviceView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity)
                .id(section)
                .animation(.easeOut(duration: 0.15), value: section)
                StatusBar()
            }
            .animation(.easeOut(duration: 0.3), value: onboardingSeen)
            .background(Theme.background)
            .toolbarBackground(Theme.background, for: .windowToolbar)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    HelpButton()
                }
            }
            .navigationTitle(section?.title ?? "")
            .navigationSubtitle("Profile: \(store.activeProfile.name)")
        }
    }
}

struct OnboardingBanner: View {
    var onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "hand.point.up.left")
                .font(.title2).foregroundStyle(Theme.signal)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text("Welcome to F75 Studio").font(.headline)
                Text("Use the sidebar to switch sections. Lighting applies instantly, and everything else saves to the keyboard with a backup before every change.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Get started") { onDismiss() }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Theme.surface)
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }
}

struct HelpButton: View {
    @State private var show = false

    var body: some View {
        Button {
            show = true
        } label: {
            Image(systemName: "questionmark.circle")
        }
        .help("Help")
        .accessibilityLabel("Help")
        .buttonStyle(.borderless)
        .sheet(isPresented: $show) { HelpSheet() }
    }
}

struct HelpSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("F75 Studio Help").font(.title2.weight(.semibold))

            Text("F75 Studio configures your AULA F75 by cable. The main sections:")
                .foregroundStyle(.secondary)

            Group {
                helpRow(icon: "light.max", title: "Lighting", text: "Pick an effect, brightness, speed and color. Changes apply instantly or on save.")
                helpRow(icon: "keyboard", title: "Key mapping", text: "Remap keys in keyboard memory (works anywhere), on this Mac (follows the profile), or build layers. Unsaved changes are marked with a pill.")
                helpRow(icon: "bolt", title: "Actions", text: "Run macros, send shortcuts, tap-and-hold keys, hyper keys and layers from F75 keys or shortcuts.")
                helpRow(icon: "record.circle", title: "Macros", text: "Record or build keystrokes, then bind them to a key under Actions.")
                helpRow(icon: "text.badge.plus", title: "Text expansion", text: "Type a short abbreviation, then space or punctuation, and it becomes longer text. Works in every app.")
                helpRow(icon: "square.stack", title: "Profiles", text: "Save different layouts. Profiles auto-switch by app when auto-switching is on.")
                helpRow(icon: "chart.bar.xaxis", title: "Insights", text: "See which keys get pressed the most.")
                helpRow(icon: "cable.connector", title: "Keyboard", text: "Sleep timer, power, backups and sync status. Writes are verified against a read-back.")
            }

            Text("If something looks off, the Diagnostics card under Keyboard copies the keyboard's data to the clipboard for you to share.")
                .font(.callout).foregroundStyle(.secondary)

            HStack {
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(width: 520, height: 610)
        .toolbarBackground(Theme.background, for: .windowToolbar)
    }

    private func helpRow(icon: String, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.title3).frame(width: 28, alignment: .leading).foregroundStyle(Theme.signal)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold))
                Text(text).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }
}

struct ConnectionBadge: View {
    @EnvironmentObject var keyboard: KeyboardService
    @EnvironmentObject var battery: BatteryMonitor
    @EnvironmentObject var engine: ActionEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
        if !engine.activeLayerNames.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: "square.3.layers.3d")
                Text("Holding: \(engine.activeLayerNames.joined(separator: ", "))").fontWeight(.semibold)
            }
            .font(.callout)
            .foregroundStyle(Theme.signal)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(Theme.signal.opacity(0.18)))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Holding " + engine.activeLayerNames.joined(separator: ", "))
        }
        if let pct = battery.percent {
            Label("Battery \(pct)%", systemImage: pct > 20 ? "battery.75" : "battery.25")
                .font(.caption)
                .foregroundStyle(pct > 20 ? Color.secondary : Color.orange)
        }
        HStack(spacing: 8) {
            Circle()
                .fill(keyboard.accessBlocked ? Color.orange : keyboard.connected ? Color.green : Color.secondary.opacity(0.5))
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(keyboard.accessBlocked ? "F75 found, no access" : keyboard.connected ? "F75 connected" : "Not connected")
                    .font(.callout.weight(.medium))
                Text(keyboard.accessBlocked ? "Allow Input Monitoring" : keyboard.connected ? "Wired" : "Use the cable to edit")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        }
        .animation(.easeOut(duration: 0.2), value: engine.activeLayerNames)
    }
}

struct StatusBar: View {
    @EnvironmentObject var keyboard: KeyboardService

    var body: some View {
        HStack(spacing: 8) {
            if keyboard.busy { ProgressView().controlSize(.small) }
            if let err = keyboard.errorMessage {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(err).lineLimit(2)
                Spacer()
                Button("Dismiss") { keyboard.errorMessage = nil }.buttonStyle(.link)
            } else if let msg = keyboard.message {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text(msg).foregroundStyle(.secondary)
                Spacer()
            } else {
                Spacer()
            }
        }
        .font(.callout)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Theme.background)
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }
}

/// Shown in place of keyboard editors when the board is not plugged in.
struct NeedsCable: View {
    @EnvironmentObject var keyboard: KeyboardService
    var what: String

    var body: some View {
        if keyboard.accessBlocked {
            AccessBlockedView()
        } else {
            cablePrompt
        }
    }

    private var cablePrompt: some View {
        VStack(spacing: 12) {
            Image(systemName: "cable.connector")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(.secondary)
            Text("Connect the cable to change \(what)")
                .font(.title3.weight(.semibold))
            Text("Set the switch on the back of the F75 to the middle position and plug it in with USB-C. Settings stay on the keyboard after you go back to wireless.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 420)
            if let hint = keyboard.connectionHint {
                Text(hint).font(.callout).foregroundStyle(.orange).frame(maxWidth: 420)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct Card<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                Text(title).font(.headline)
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.hairline))
    }
}

/// Header above a sidebar-style list: title on the left, delete and add on the right.
/// Shared by Profiles and Macros so every list page has its controls in the same place.
struct ListHeader<Extra: View>: View {
    let title: String
    let addHelp: String
    let deleteHelp: String
    var deleteDisabled: Bool
    let onAdd: () -> Void
    let onDelete: () -> Void
    @ViewBuilder var extra: Extra

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(title).font(.headline)
                Spacer()
                extra
                Button(action: onDelete) { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .disabled(deleteDisabled)
                    .help(deleteHelp)
                    .accessibilityLabel(deleteHelp)
                Button(action: onAdd) { Label("New", systemImage: "plus") }
                    .help(addHelp)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            Divider()
        }
    }
}

extension ListHeader where Extra == EmptyView {
    init(title: String, addHelp: String, deleteHelp: String, deleteDisabled: Bool,
         onAdd: @escaping () -> Void, onDelete: @escaping () -> Void) {
        self.init(title: title, addHelp: addHelp, deleteHelp: deleteHelp, deleteDisabled: deleteDisabled,
                  onAdd: onAdd, onDelete: onDelete, extra: { EmptyView() })
    }
}
