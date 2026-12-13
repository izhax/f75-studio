import SwiftUI
import AppKit

enum Theme {
    /// The board's plate, close to the F75's dark case.
    static let plate = Color(red: 0.13, green: 0.14, blue: 0.15)
    static let plateEdge = Color(red: 0.22, green: 0.23, blue: 0.25)
    /// Selection and focus color.
    static let signal = Color(red: 0.39, green: 0.71, blue: 0.86)
    /// Gradient grey keycaps: graphite on the function row to pale grey on the bottom row.
    static let capTop = Color(red: 0.20, green: 0.21, blue: 0.23)
    static let capBottom = Color(red: 0.76, green: 0.77, blue: 0.79)

    static func cap(forRowY y: Double) -> Color {
        let t = min(1, max(0, y / 212))
        return mix(capTop, capBottom, t)
    }

    static func legend(forRowY y: Double) -> Color {
        y / 212 < 0.55 ? Color.white.opacity(0.88) : Color.black.opacity(0.78)
    }

    static func mix(_ a: Color, _ b: Color, _ t: Double) -> Color {
        let ca = NSColor(a).usingColorSpace(.sRGB) ?? .black
        let cb = NSColor(b).usingColorSpace(.sRGB) ?? .black
        return Color(
            red: ca.redComponent + (cb.redComponent - ca.redComponent) * t,
            green: ca.greenComponent + (cb.greenComponent - ca.greenComponent) * t,
            blue: ca.blueComponent + (cb.blueComponent - ca.blueComponent) * t
        )
    }
}

extension RGB {
    var color: Color { Color(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255) }

    init(_ color: Color) {
        let c = NSColor(color).usingColorSpace(.sRGB) ?? .white
        self.init(
            r: UInt8(max(0, min(255, (c.redComponent * 255).rounded()))),
            g: UInt8(max(0, min(255, (c.greenComponent * 255).rounded()))),
            b: UInt8(max(0, min(255, (c.blueComponent * 255).rounded())))
        )
    }

    var isDark: Bool { Int(r) + Int(g) + Int(b) < 30 }
}

/// Draws the F75. LEDs sit under the bottom edge of each cap, as on the south-facing board.
struct KeyboardCanvas: View {
    var led: (PhysicalKey) -> Color? = { _ in nil }
    var legend: (PhysicalKey) -> String? = { _ in nil }
    var marked: (PhysicalKey) -> Bool = { _ in false }
    var disabled: (PhysicalKey) -> Bool = { _ in false }
    var selected: Set<String> = []
    var onTap: ((PhysicalKey) -> Void)?
    /// When set, dragging across keys calls this for each key under the pointer.
    var onPaint: ((PhysicalKey) -> Void)?

    private let pad = 14.0

    var body: some View {
        GeometryReader { geo in
            let scale = (geo.size.width - pad * 2) / F75Layout.width
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 18 * scale, style: .continuous)
                    .fill(Theme.plate)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18 * scale, style: .continuous)
                            .strokeBorder(Theme.plateEdge, lineWidth: 1)
                    )
                ForEach(F75Layout.keys) { key in
                    KeyCap(
                        key: key,
                        interactive: onTap != nil || onPaint != nil,
                        scale: scale,
                        led: led(key),
                        override: legend(key),
                        marked: marked(key),
                        isDisabled: disabled(key),
                        isSelected: selected.contains(key.id)
                    )
                    .frame(width: key.w * scale, height: key.h * scale)
                    .offset(x: pad + key.x * scale, y: pad + key.y * scale)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(key.label + (legend(key).map { ", mapped to \($0)" } ?? ""))
                    .accessibilityValue(disabled(key) ? "unavailable" : (selected.contains(key.id) ? "selected" : ""))
                    .accessibilityAddTraits(disabled(key) ? [] : (selected.contains(key.id) ? [.isButton, .isSelected] : [.isButton]))
                    .accessibilityAction(.default) {
                        guard !disabled(key) else { return }
                        if let onPaint { onPaint(key) } else { onTap?(key) }
                    }
                    .onTapGesture {
                        guard !disabled(key) else { return }
                        if let onPaint { onPaint(key) } else { onTap?(key) }
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(paintGesture(scale: scale), including: onPaint == nil ? .subviews : .all)
        }
        .aspectRatio((F75Layout.width + pad * 2) / (F75Layout.height + pad * 2), contentMode: .fit)
    }

    private func paintGesture(scale: Double) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                guard let onPaint else { return }
                let x = (value.location.x - pad) / scale
                let y = (value.location.y - pad) / scale
                if let key = F75Layout.keys.first(where: { x >= $0.x && x <= $0.x + $0.w && y >= $0.y && y <= $0.y + $0.h }),
                   !disabled(key) {
                    onPaint(key)
                }
            }
    }
}

private struct KeyCap: View {
    let key: PhysicalKey
    let interactive: Bool
    let scale: Double
    let led: Color?
    let override: String?
    let marked: Bool
    let isDisabled: Bool
    let isSelected: Bool
    @State private var hovering = false

    var body: some View {
        let radius = 5 * scale
        ZStack {
            if let led {
                // South-facing glow along the bottom edge.
                Capsule()
                    .fill(led)
                    .frame(height: 6 * scale)
                    .padding(.horizontal, 4 * scale)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .offset(y: 2 * scale)
                    .blur(radius: 4 * scale)
                    .opacity(0.95)
            }
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Theme.cap(forRowY: key.y))
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(LinearGradient(colors: [.white.opacity(0.10), .clear], startPoint: .top, endPoint: .center))
                )
                .overlay(alignment: .bottom) {
                    if let led {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(led.opacity(0.85))
                            .frame(height: 3 * scale)
                            .padding(.horizontal, 3 * scale)
                            .padding(.bottom, 1.5 * scale)
                    }
                }
                .padding(1.5 * scale)
            VStack(spacing: 1 * scale) {
                Text(key.label)
                    .font(.system(size: max(7, 9.5 * scale), weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.legend(forRowY: key.y))
                if let override {
                    Text(override)
                        .font(.system(size: max(6, 7.5 * scale), weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.signal)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, 2 * scale)
                }
            }
            .padding(.bottom, 4 * scale)
            if marked {
                Circle()
                    .fill(Theme.signal)
                    .frame(width: 5 * scale, height: 5 * scale)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(5 * scale)
            }
            if isSelected {
                RoundedRectangle(cornerRadius: radius + 1, style: .continuous)
                    .strokeBorder(Theme.signal, lineWidth: max(1.5, 2 * scale))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Color.white.opacity(hovering && interactive && !isDisabled ? 0.10 : 0))
                .padding(1.5 * scale)
                .allowsHitTesting(false)
        )
        .scaleEffect(hovering && interactive && !isDisabled ? 1.03 : 1)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isSelected)
        .opacity(isDisabled ? 0.38 : 1)
        .accessibilityElement()
        .accessibilityLabel(key.label + (override.map { ", mapped to \($0)" } ?? ""))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

extension KeyboardCanvas {
    /// Widest the on-screen keyboard grows. Past this it only eats vertical space
    /// and pushes the controls below it off screen.
    static let maxDisplayWidth: CGFloat = 980
}
