import Foundation
import SwiftUI

/// Counts key presses per physical key. Only totals are kept, never the order or the text typed.
final class HeatmapStore: ObservableObject {
    @Published private(set) var counts: [UInt16: Int] = [:]
    @Published var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: "heatmapEnabled") }
    }

    private var live: [UInt16: Int] = [:]
    private var publishScheduled = false
    private var saveScheduled = false
    private var url: URL { AppPaths.support.appendingPathComponent("heatmap.json") }

    init() {
        enabled = UserDefaults.standard.bool(forKey: "heatmapEnabled")
        if let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([String: Int].self, from: data) {
            live = Dictionary(uniqueKeysWithValues: saved.compactMap { k, v in UInt16(k).map { ($0, v) } })
            counts = live
        }
    }

    var total: Int { counts.values.reduce(0, +) }

    /// Called from the event tap on the main thread.
    func record(usage: UInt16?) {
        guard enabled, let usage else { return }
        live[usage, default: 0] += 1
        if !publishScheduled {
            publishScheduled = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self else { return }
                self.publishScheduled = false
                self.counts = self.live
            }
        }
        if !saveScheduled {
            saveScheduled = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
                self?.saveScheduled = false
                self?.save()
            }
        }
    }

    func save() {
        let out = Dictionary(uniqueKeysWithValues: live.map { (String($0.key), $0.value) })
        try? JSONEncoder().encode(out).write(to: url, options: .atomic)
    }

    func reset() {
        live = [:]
        counts = [:]
        save()
    }
}

struct InsightsView: View {
    @EnvironmentObject var heatmap: HeatmapStore
    @EnvironmentObject var engine: ActionEngine

    private var maxCount: Int { F75Layout.keys.compactMap { $0.usage.flatMap { heatmap.counts[$0] } }.max() ?? 0 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !engine.running { PermissionBanner() }

                KeyboardCanvas(
                    led: heat,
                    legend: { key in
                        guard heatmap.total > 0, let u = key.usage, let c = heatmap.counts[u], c > 0 else { return nil }
                        return c >= 1000 ? String(format: "%.1fk", Double(c) / 1000) : "\(c)"
                    }
                )
                .frame(maxWidth: KeyboardCanvas.maxDisplayWidth).frame(maxWidth: .infinity)
                .animation(.easeOut(duration: 0.4), value: heatmap.counts)

                AdaptiveSide(sideWidth: 300, threshold: 1140) {
                    Card(title: "Most used") {
                        if ranked.isEmpty {
                            Text(heatmap.enabled ? "Start typing. Counts appear within a second." : "Turn on counting to see which keys you use most.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(Array(ranked.prefix(10).enumerated()), id: \.offset) { i, item in
                            HStack {
                                Text("\(i + 1)").monospacedDigit().foregroundStyle(.secondary).frame(width: 22, alignment: .trailing)
                                Text(item.label)
                                Spacer()
                                Text("\(item.count)").monospacedDigit()
                                Text(percent(item.count)).monospacedDigit().foregroundStyle(.secondary).frame(width: 52, alignment: .trailing)
                            }
                        }
                    }
                } side: {
                    VStack(spacing: 16) {
                        Card(title: "Counting") {
                            Toggle("Count key presses", isOn: $heatmap.enabled)
                            Text("Stored only on this Mac. Only per-key totals are kept, never what you type. Presses from other keyboards with the same keys are counted too.")
                                .font(.callout).foregroundStyle(.secondary)
                            LabeledContent("Total presses", value: "\(heatmap.total)")
                            Button("Reset counts", role: .destructive) { heatmap.reset() }
                                .disabled(heatmap.total == 0)
                        }
                        if !unused.isEmpty && heatmap.total > 2000 {
                            Card(title: "Never pressed") {
                                Text(unused.joined(separator: ", "))
                                Text("Good candidates for actions or layer keys.")
                                    .font(.callout).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
    }

    private var ranked: [(label: String, count: Int)] {
        F75Layout.keys.compactMap { key in
            guard let u = key.usage, let c = heatmap.counts[u], c > 0 else { return nil }
            return (key.label, c)
        }
        .sorted { $0.count > $1.count }
    }

    private var unused: [String] {
        F75Layout.keys.filter { k in k.usage.map { (heatmap.counts[$0] ?? 0) == 0 } ?? false }.map { $0.label }
    }

    private func percent(_ c: Int) -> String {
        let t = heatmap.total
        return t == 0 ? "" : String(format: "%.1f%%", Double(c) * 100 / Double(t))
    }

    private func heat(_ key: PhysicalKey) -> Color? {
        guard let u = key.usage, let c = heatmap.counts[u], c > 0, maxCount > 0 else { return nil }
        let t = sqrt(Double(c) / Double(maxCount))
        // Cool to hot: blue, teal, amber, red.
        return Color(hue: 0.62 - 0.62 * t, saturation: 0.85, brightness: 0.55 + 0.45 * t)
    }
}
