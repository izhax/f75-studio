import SwiftUI

private struct LightingDraft: Equatable {
    var settings: LightingSettings
    var color: RGB
    var perKey: PerKeyBank
}

/// Approximates each hardware effect on screen so you can judge it before it reaches the keyboard.
enum EffectPreview {
    static func color(effect e: Effect, key: PhysicalKey, time t: Double, settings s: LightingSettings, base: Color) -> Color? {
        guard e.hasParameters, s.brightness > 0 else { return nil }
        let level = 0.3 + 0.7 * Double(s.brightness) / 9
        let rate = e.supportsSpeed ? 0.35 + Double(s.speed) * 0.45 : 0
        let x = (key.x + key.w / 2) / F75Layout.width
        let y = (key.y + key.h / 2) / F75Layout.height
        let seed = Double((key.usage.map(Int.init) ?? 53) &* 2654435761 % 1000) / 1000
        let rainbow = s.colorful || !e.supportsColor

        func paint(_ hueShift: Double, _ intensity: Double) -> Color? {
            let i = max(0, min(1, intensity)) * level
            guard i > 0.02 else { return nil }
            if rainbow {
                let h = (hueShift.truncatingRemainder(dividingBy: 1) + 1).truncatingRemainder(dividingBy: 1)
                return Color(hue: h, saturation: 0.85, brightness: i)
            }
            return base.opacity(i)
        }
        func band(_ pos: Double, width: Double) -> Double { max(0, 1 - abs(pos) / width) }
        let phase = t * rate

        switch e.id {
        case 1: return paint(x, 1)
        case 2: return paint(x, 0.15 + 0.85 * (0.5 + 0.5 * sin(phase * 2.2)))
        case 3: return paint(x - phase * 0.25, 1)
        case 6:
            let a = atan2(y - 0.5, (x - 0.5) * 2.6) / (2 * .pi)
            return paint(a + phase * 0.2, 1)
        case 10, 11, 14:
            let p = (phase * 0.35).truncatingRemainder(dividingBy: 1.4) - 0.2
            let d = e.id == 14 ? (x - abs(sin(phase * 0.5))) : (x - p)
            return paint(x + phase * 0.1, band(d, width: e.id == 11 ? 0.35 : 0.14))
        case 13:
            return paint(x + phase * 0.1, 0.5 + 0.5 * sin((x * 6 - phase * 2.5) + y * 2))
        case 15, 18:
            let a = atan2(y - 0.5, (x - 0.5) * 2.6) / (2 * .pi) + 0.5
            let sweep = (a - phase * 0.18).truncatingRemainder(dividingBy: 1)
            return paint(a, sweep < 0 ? 1 + sweep : sweep)
        case 16: return paint(y - phase * 0.25, 1)
        default:
            // Twinkle family: flash away, raindrops, ripples, stars, fade, reactive, blossom.
            let v = 0.5 + 0.5 * sin(phase * 3 + seed * 40)
            return paint(seed + phase * 0.05, pow(v, 6))
        }
    }
}

struct LightingView: View {
    @EnvironmentObject var keyboard: KeyboardService
    @EnvironmentObject var store: ProfileStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var controlActiveState
    @AppStorage("liveApply") private var live = true

    @State private var draft = LightingSettings(effect: 1, brightness: 5, speed: 2, colorful: false)
    @State private var effectColor = Color.white
    @State private var perKey = PerKeyBank(bytes: [UInt8](repeating: 0, count: 378))
    @State private var brush = Color(red: 0.39, green: 0.71, blue: 0.86)
    @State private var loadedFrom: DeviceSnapshot?
    @State private var pendingWrite: DispatchWorkItem?

    private var effect: Effect { Effect.named(draft.effect) }
    private var current: LightingDraft { LightingDraft(settings: draft, color: RGB(effectColor), perKey: perKey) }

    private var dirty: Bool {
        guard let snap = keyboard.snapshot else { return false }
        let target = (try? KeyboardService.lightingTarget(
            snap, draft,
            color: effect.supportsColor ? RGB(effectColor) : nil,
            perKey: effect.isPerKey ? perKey : nil
        )) ?? snap
        return target != snap
    }

    var body: some View {
        if keyboard.snapshot == nil {
            NeedsCable(what: "lighting")
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    preview.frame(maxWidth: KeyboardCanvas.maxDisplayWidth).frame(maxWidth: .infinity)

                    AdaptiveSide(sideWidth: 320, threshold: 1180) {
                        effectPicker
                    } side: {
                        VStack(spacing: 16) {
                            if effect.isPerKey { perKeyTools } else { parameters }
                            actions
                        }
                    }
                }
                .padding(20)
                .animation(.spring(response: 0.3, dampingFraction: 0.85), value: draft.effect)
            }
            .onAppear(perform: loadFromKeyboard)
            .onChange(of: keyboard.snapshot) { _ in
                // Do not overwrite edits that are still on their way to the keyboard.
                guard !keyboard.liveActive, pendingWrite == nil else { return }
                if loadedFrom != keyboard.snapshot { loadFromKeyboard() }
            }
            .onChange(of: current) { _ in scheduleLiveWrite() }
        }
    }

    // MARK: Preview

    @ViewBuilder
    private var preview: some View {
        let animated = effect.hasParameters && !reduceMotion && draft.effect != 1
        if animated {
            // Only animate while this window is in front. The action engine handles keystrokes on
            // the main thread too, so a preview redrawing in the background would slow typing.
            TimelineView(.animation(minimumInterval: 1.0 / 20, paused: controlActiveState == .inactive)) { ctx in
                canvas(time: ctx.date.timeIntervalSinceReferenceDate)
            }
        } else {
            canvas(time: 0)
        }
    }

    private func canvas(time: Double) -> some View {
        KeyboardCanvas(
            led: { key in
                if effect.isPerKey {
                    guard let m = key.matrix else { return nil }
                    let c = perKey.color(at: m)
                    return c.isDark ? nil : c.color
                }
                return EffectPreview.color(effect: effect, key: key, time: time, settings: draft, base: effectColor)
            },
            onPaint: painter
        )
    }

    private var painter: ((PhysicalKey) -> Void)? {
        effect.isPerKey ? paint : nil
    }

    // MARK: Sections

    private var effectPicker: some View {
        Card(title: "Effect") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], spacing: 8) {
                ForEach(Effect.all) { e in
                    EffectChip(name: e.name, selected: e.id == draft.effect) { selectEffect(e.id) }
                }
            }
        }
    }

    private var parameters: some View {
        Card(title: "Settings") {
            if effect.hasParameters {
                LabeledContent("Brightness") {
                    HStack {
                        Slider(value: intBinding(\.brightness), in: 0...9, step: 1)
                            .accessibilityLabel("Brightness")
                            .accessibilityValue("\(draft.brightness)")
                        Text("\(draft.brightness)").monospacedDigit().frame(width: 18)
                    }
                }
                LabeledContent("Speed") {
                    HStack {
                        Slider(value: intBinding(\.speed), in: 0...4, step: 1)
                            .accessibilityLabel("Speed")
                            .accessibilityValue("\(draft.speed)")
                        Text("\(draft.speed)").monospacedDigit().frame(width: 18)
                    }
                }
                .disabled(!effect.supportsSpeed)
                if effect.supportsColor {
                    Toggle("Rainbow colors", isOn: $draft.colorful)
                    ColorPicker("Color", selection: $effectColor, supportsOpacity: false)
                        .disabled(draft.colorful)
                    SwatchRow(selection: $effectColor).disabled(draft.colorful)
                    if !draft.colorful { LEDCorrectionControls(onChange: scheduleLiveWrite) }
                } else {
                    Text("This effect uses its own built-in colors.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            } else {
                Text("The backlight is off.").foregroundStyle(.secondary)
            }
        }
    }

    private var perKeyTools: some View {
        Card(title: "Paint keys") {
            ColorPicker("Brush", selection: $brush, supportsOpacity: false)
            SwatchRow(selection: $brush)
            LEDCorrectionControls(onChange: scheduleLiveWrite)
            Text("Click or drag across keys to paint them.")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("Fill all") { fill { _ in RGB(brush) } }
                Button("Clear") { fill { _ in .black } }
            }
            Divider()
            Text("Presets").font(.subheadline.weight(.medium))
            HStack {
                Button("Gradient") { presetGradient() }
                Button("Rainbow rows") { presetRows() }
                Button("WASD") { presetGaming() }
            }
        }
    }

    private var actions: some View {
        Card {
            Toggle("Apply changes instantly", isOn: $live)
            if !live {
                HStack {
                    Button("Revert") { loadFromKeyboard() }.disabled(!dirty || keyboard.busy)
                    Spacer()
                    Button("Save to keyboard") { save() }
                        .keyboardShortcut("s")
                        .buttonStyle(.borderedProminent)
                        .disabled(!dirty || keyboard.busy)
                }
            } else {
                Text(keyboard.liveActive ? "Sending to keyboard..." : "In sync with the keyboard.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .contentTransition(.opacity)
            }
            if !effect.isPerKey {
                Button("Use this lighting in profile \"\(store.activeProfile.name)\"") {
                    var p = store.activeProfile
                    p.lighting = LightingPreset(settings: draft, color: effect.supportsColor ? RGB(effectColor) : nil)
                    store.update(p)
                }
                .buttonStyle(.link)
                .font(.callout)
            }
        }
    }

    // MARK: Editing

    private func scheduleLiveWrite() {
        guard live, keyboard.snapshot != nil else { return }
        pendingWrite?.cancel()
        let work = DispatchWorkItem {
            pendingWrite = nil
            keyboard.liveLighting(
                draft,
                color: effect.supportsColor ? RGB(effectColor) : nil,
                perKey: effect.isPerKey ? perKey : nil
            )
        }
        pendingWrite = work
        // One write after you stop dragging, instead of one per slider step.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    private func intBinding(_ path: WritableKeyPath<LightingSettings, Int>) -> Binding<Double> {
        Binding(get: { Double(draft[keyPath: path]) }, set: { draft[keyPath: path] = Int($0.rounded()) })
    }

    private func selectEffect(_ id: Int) {
        guard let snap = keyboard.snapshot else { return }
        // Each effect keeps its own brightness, speed and color on the keyboard.
        draft = snap.config.with(effectID: id)
        if let c = keyboard.screenColor(effect: id) { effectColor = c.color }
    }

    private func paint(_ key: PhysicalKey) {
        guard let m = key.matrix else { return }
        let c = RGB(brush)
        if perKey.color(at: m) != c { perKey.set(c, at: m) }
    }

    private func fill(_ color: (PhysicalKey) -> RGB) {
        var next = perKey
        for key in F75Layout.keys {
            if let m = key.matrix { next.set(color(key), at: m) }
        }
        perKey = next
    }

    private func presetGradient() {
        let a = RGB(brush)
        fill { key in
            let t = key.x / F75Layout.width
            return RGB(
                r: UInt8(Double(a.r) * (1 - t) + 38 * t),
                g: UInt8(Double(a.g) * (1 - t) + 38 * t),
                b: UInt8(Double(a.b) * (1 - t) + 38 * t)
            )
        }
    }

    private func presetRows() {
        fill { key in RGB(Color(hue: Double(Int(key.y / 40)) / 6, saturation: 0.9, brightness: 1)) }
    }

    private func presetGaming() {
        let highlight: Set<UInt16> = [26, 4, 22, 7, 82, 80, 81, 79, 225, 44]
        let base = RGB(r: 40, g: 40, b: 44)
        fill { key in
            guard let u = key.usage else { return base }
            return highlight.contains(u) ? RGB(brush) : base
        }
    }

    private func loadFromKeyboard() {
        guard let snap = keyboard.snapshot else { return }
        loadedFrom = snap
        draft = snap.config.lighting()
        if let c = keyboard.screenColor(effect: draft.effect) { effectColor = c.color }
        perKey = keyboard.screenPerKey ?? snap.perKey
    }

    private func save() {
        keyboard.applyLighting(
            draft,
            color: effect.supportsColor ? RGB(effectColor) : nil,
            perKey: effect.isPerKey ? perKey : nil,
            note: effect.isPerKey ? "per-key colors" : "lighting effect"
        )
    }
}

private struct EffectChip: View {
    let name: String
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(name)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(selected ? Theme.signal.opacity(0.22) : Color.primary.opacity(hovering ? 0.09 : 0.05))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(selected ? Theme.signal : .clear, lineWidth: 1.5)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: selected)
        .accessibilityLabel(name)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(selected ? "selected" : "")
    }
}

/// Quick color choices next to the system color picker.
struct SwatchRow: View {
    @Binding var selection: Color
    private let colors: [Color] = [
        Color(red: 0.39, green: 0.71, blue: 0.86), Color(red: 0.36, green: 0.79, blue: 0.65),
        Color(red: 0.94, green: 0.60, blue: 0.48), Color(red: 0.69, green: 0.66, blue: 0.93),
        Color(red: 0.98, green: 0.78, blue: 0.46), Color(red: 0.95, green: 0.94, blue: 0.91),
    ]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(colors.indices, id: \.self) { i in
                let on = RGB(colors[i]) == RGB(selection)
                Circle()
                    .fill(colors[i])
                    .frame(width: 22, height: 22)
                    .overlay(Circle().strokeBorder(Color.primary.opacity(on ? 0.8 : 0.12), lineWidth: on ? 2 : 1))
                    .scaleEffect(on ? 1.1 : 1)
                    .animation(.spring(response: 0.25), value: on)
                    .onTapGesture { selection = colors[i] }
                    .accessibilityLabel("Color \(i + 1)")
                    .accessibilityValue(on ? "selected" : "")
                    .accessibilityAddTraits(.isButton)
            }
        }
    }
}

/// Toggle and warmth slider for matching the keyboard's LEDs to on-screen colors.
private struct LEDCorrectionControls: View {
    @AppStorage(LEDColor.enabledKey) private var enabled = true
    @AppStorage(LEDColor.warmthKey) private var warmth = 0.5
    var onChange: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Match LEDs to screen colors", isOn: $enabled)
            if enabled {
                LabeledContent("Warmth") {
                    HStack(spacing: 6) {
                        Image(systemName: "snowflake").font(.caption).foregroundStyle(.secondary)
                        Slider(value: $warmth, in: 0...1)
                            .accessibilityLabel("Warmth")
                            .accessibilityValue("\(Int(warmth * 100)) percent")
                        Image(systemName: "flame").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text("LEDs show pale colors bluer than a screen. If whites or creams still look blue on the keyboard, move toward warm.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.top, 4)
        .onChange(of: enabled) { _ in onChange() }
        .onChange(of: warmth) { _ in onChange() }
    }
}
