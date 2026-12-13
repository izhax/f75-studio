import SwiftUI

/// Read-only summary of what is stored on the keyboard right now.
/// It is driven by `KeyboardService.snapshot`, which is replaced with a fresh readback
/// after every write, so it updates on its own whenever a change is saved.
struct OnKeyboardCard: View {
    @EnvironmentObject var keyboard: KeyboardService

    var body: some View {
        Card(title: "On keyboard") {
            if let snap = keyboard.snapshot {
                content(snap)
            } else {
                Text(keyboard.connected ? "Reading settings…" : "Connect the keyboard by cable with the switch on wired to see its settings.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func content(_ snap: DeviceSnapshot) -> some View {
        let light = snap.config.lighting()
        let effect = Effect.named(light.effect)

        if let date = keyboard.snapshotDate {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text("Read back from the keyboard \(date.formatted(date: .omitted, time: .standard))")
                    .font(.caption).foregroundStyle(.secondary)
                if keyboard.busy { ProgressView().controlSize(.small) }
            }
        }

        section("Lighting")
        row("Effect", effect.name)
        if effect.hasParameters {
            row("Brightness", "\(light.brightness) of 9")
            if effect.supportsSpeed { row("Speed", "\(light.speed) of 4") }
            if effect.supportsColor {
                if light.colorful {
                    row("Color", "Multicolor")
                } else if let c = keyboard.screenColor(effect: light.effect) {
                    LabeledContent("Color") {
                        HStack(spacing: 6) {
                            swatch(c)
                            Text(hex(c)).font(.body.monospaced())
                        }
                    }
                }
            }
        }
        LabeledContent("Per-key colors") {
            let colors = perKeyColors(keyboard.screenPerKey ?? snap.perKey)
            HStack(spacing: 4) {
                ForEach(Array(colors.prefix(10).enumerated()), id: \.offset) { swatch($0.element) }
                Text(perKeySummary(colors, active: effect.isPerKey)).foregroundStyle(.secondary)
            }
        }

        section("Power")
        row("Sleep after", sleepText(snap.config.sleepSeconds))

        section("Key maps")
        keymapRows(title: "Base layer", items: baseRemaps(snap.baseMap), empty: "Factory layout")
        keymapRows(title: "Fn layer", items: fnAssignments(snap.fnMap), empty: "Nothing assigned")
    }

    // MARK: Pieces

    private func section(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.top, 4)
    }

    private func row(_ label: String, _ value: String) -> some View {
        LabeledContent(label, value: value)
    }

    private func swatch(_ c: RGB) -> some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(c.color)
            .frame(width: 14, height: 14)
            .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(Color.primary.opacity(0.2)))
    }

    @ViewBuilder
    private func keymapRows(title: String, items: [(String, String)], empty: String) -> some View {
        if items.isEmpty {
            row(title, empty)
        } else {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(items, id: \.0) { item in
                        HStack {
                            Text(item.0).frame(width: 90, alignment: .leading)
                            Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary)
                            Text(item.1)
                        }
                        .font(.callout)
                    }
                }
                .padding(.top, 4)
            } label: {
                LabeledContent(title, value: "\(items.count) key\(items.count == 1 ? "" : "s")")
            }
        }
    }

    // MARK: Data

    /// Base-layer keys whose action differs from the key's own factory usage.
    private func baseRemaps(_ map: KeymapBank) -> [(String, String)] {
        F75Layout.keys.compactMap { key in
            guard let usage = key.usage, let m = key.matrix, let action = map.action(at: m) else { return nil }
            if action == .key(usage) { return nil }
            if case .raw = action { return nil }
            return (key.label, action.label)
        }
    }

    /// Everything assigned on the Fn layer (media keys and so on).
    private func fnAssignments(_ map: KeymapBank) -> [(String, String)] {
        F75Layout.keys.compactMap { key in
            guard !key.isFn, let m = key.matrix, let action = map.action(at: m) else { return nil }
            if case .raw = action { return nil }
            if case .key(0) = action { return nil }
            return (key.label, action.label)
        }
    }

    private func perKeyColors(_ bank: PerKeyBank) -> [RGB] {
        var seen: [RGB] = []
        for key in F75Layout.keys {
            guard let m = key.matrix else { continue }
            let c = bank.color(at: m)
            if c != .black, !seen.contains(c) { seen.append(c) }
        }
        return seen
    }

    private func perKeySummary(_ colors: [RGB], active: Bool) -> String {
        let base = colors.isEmpty ? "None set" : "\(colors.count) color\(colors.count == 1 ? "" : "s")"
        return active ? base + ", in use" : base + (colors.isEmpty ? "" : ", not the active effect")
    }

    private func sleepText(_ s: Int) -> String {
        if s == 0 { return "Never" }
        if s < 60 { return "\(s) seconds" }
        return s % 60 == 0 ? "\(s / 60) min" : "\(s / 60) min \(s % 60) s"
    }

    private func hex(_ c: RGB) -> String { String(format: "#%02X%02X%02X", c.r, c.g, c.b) }
}
