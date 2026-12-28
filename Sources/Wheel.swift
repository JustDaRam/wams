import SwiftUI

/// Hue is the angle, strength is the distance from the middle.
struct WheelColor: Equatable {
    var hue = 0.0, strength = 0.0, brightness = 1.0
    init(_ c: Color) {
        let n = NSColor(c).usingColorSpace(.sRGB) ?? .white
        hue = n.hueComponent; strength = n.saturationComponent; brightness = n.brightnessComponent
    }
    /// `x` and `y` run from -1 to 1 across the wheel.
    init(x: Double, y: Double, brightness: Double) {
        let turn = atan2(y, x) / (2 * .pi)
        hue = turn < 0 ? turn + 1 : turn
        strength = min(1, hypot(x, y)); self.brightness = brightness
    }
    var spot: CGPoint { CGPoint(x: cos(hue * 2 * .pi) * strength, y: sin(hue * 2 * .pi) * strength) }
    var color: Color {
        Color(nsColor: NSColor(colorSpace: .sRGB, hue: hue, saturation: strength, brightness: brightness, alpha: 1))
    }
}

/// One wheel, one or two handles. Dragging starts a custom pair from the colors in use.
struct TideWheel: View {
    @ObservedObject var settings: Settings
    @State private var held: Int?
    private let size = 172.0

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle().fill(AngularGradient(colors: stride(from: 0.0, through: 1, by: 1.0 / 12).map { Color(hue: $0, saturation: 1, brightness: 1) }, center: .center))
                Circle().fill(RadialGradient(colors: [.white, .white.opacity(0)], center: .center, startRadius: 0, endRadius: size / 2))
                if settings.twoColors { handle(1) }
                handle(0)
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                let x = g.location.x / size * 2 - 1, y = g.location.y / size * 2 - 1
                if held == nil {
                    func gap(_ i: Int) -> Double { let s = value(i).spot; return hypot(s.x - x, s.y - y) }
                    held = settings.twoColors && gap(1) < gap(0) ? 1 : 0
                }
                set(held!, WheelColor(x: x, y: y, brightness: value(held!).brightness))
            }.onEnded { _ in held = nil })
            .accessibilityLabel("Color wheel")

            VStack(alignment: .leading, spacing: 14) {
                shade(0, "First")
                if settings.twoColors { shade(1, "Second") }
            }
        }
    }

    private func value(_ i: Int) -> WheelColor { let p = settings.pair; return WheelColor(i == 0 ? p.0 : p.1) }
    private func set(_ i: Int, _ c: WheelColor) { settings.customize(first: i == 0 ? c.color : nil, second: i == 1 ? c.color : nil) }

    private func handle(_ i: Int) -> some View {
        let v = value(i)
        return Circle().fill(v.color).frame(width: 24, height: 24)
            .overlay(Circle().stroke(.white, lineWidth: 2.5))
            .overlay(Text("\(i + 1)").font(.system(size: 11, weight: .bold)).foregroundStyle(.white).shadow(color: .black, radius: 1.5))
            .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
            .offset(x: v.spot.x * size / 2, y: v.spot.y * size / 2)
            .allowsHitTesting(false)
    }

    private func shade(_ i: Int, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.caption).foregroundStyle(.secondary)
            Slider(value: Binding(get: { value(i).brightness }, set: { var v = value(i); v.brightness = $0; set(i, v) }), in: 0.2...1)
                .controlSize(.small).accessibilityLabel("\(name) color brightness")
        }
    }
}
