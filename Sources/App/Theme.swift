import SwiftUI

/// Colori dell'enrosadira: le rocce delle Dolomiti che al tramonto diventano rosa.
enum Theme {
    private static func rgb(_ h: UInt) -> UIColor {
        UIColor(red: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1)
    }
    private static func dyn(_ light: UInt, _ dark: UInt) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? rgb(dark) : rgb(light) })
    }
    static let coral = dyn(0xD9432F, 0xFF8A70)
    static let plum = dyn(0x6B3A6E, 0xD2A4DA)
    static let peach = Color(uiColor: rgb(0xFFB89E))
    static let night = Color(uiColor: rgb(0x2A1533))
    static let snow = dyn(0xFBF6F4, 0x170D1C)
    static let surface = dyn(0xFFFFFF, 0x28192F)
    static let tileA = dyn(0xFFE3D8, 0x49261F)
    static let tileB = dyn(0xEBDDF1, 0x3A2544)
    static let tileC = dyn(0xDCEBF3, 0x1D3441)
    static let tileD = dyn(0xF9E9C2, 0x43341A)
    static let glow = LinearGradient(colors: [Color(uiColor: rgb(0xD9432F)), Color(uiColor: rgb(0x9A2C62))], startPoint: .topLeading, endPoint: .bottomTrailing)
}

extension View {
    func card(_ color: Color = Theme.surface) -> some View {
        padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(color, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }
}

struct Stat: View {
    let label: String
    let value: String
    var unit = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.subheadline).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value).font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
                Text(unit).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .card()
        .accessibilityElement(children: .combine)
    }
}

struct ScoreRing: View {
    let value: Int?
    var ink: Color = Theme.coral
    var body: some View {
        ZStack {
            Circle().stroke(ink.opacity(0.2), lineWidth: 10)
            Circle().trim(from: 0, to: Double(value ?? 0) / 100)
                .stroke(ink, style: StrokeStyle(lineWidth: 10, lineCap: .round)).rotationEffect(.degrees(-90))
            Text(value.map(String.init) ?? "–").font(.system(size: 32, weight: .bold, design: .rounded))
        }
        .padding(5)
        .accessibilityElement(children: .ignore).accessibilityLabel(value.map { "Punteggio \($0) su 100" } ?? "Nessun punteggio")
    }
}

/// Le cime rosa usate come sfondo dei riquadri principali.
struct Peaks: View {
    private static let back: [(Double, Double)] = [(0, 0.55), (0.12, 0.38), (0.2, 0.46), (0.33, 0.16), (0.39, 0.3), (0.46, 0.22), (0.58, 0.5), (0.7, 0.3), (0.78, 0.4), (0.88, 0.24), (1, 0.48)]
    private static let front: [(Double, Double)] = [(0, 0.78), (0.18, 0.62), (0.34, 0.76), (0.52, 0.6), (0.68, 0.74), (0.86, 0.58), (1, 0.7)]

    var body: some View {
        Canvas { ctx, size in
            func shape(_ p: [(Double, Double)]) -> Path {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height))
                for (x, y) in p { path.addLine(to: CGPoint(x: x * size.width, y: y * size.height)) }
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.closeSubpath()
                return path
            }
            let all = CGRect(origin: .zero, size: size)
            ctx.fill(Path(all), with: .linearGradient(
                Gradient(colors: [Color(red: 0.35, green: 0.16, blue: 0.36), Color(red: 0.8, green: 0.35, blue: 0.38)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height * 0.7)))
            ctx.fill(shape(Self.back), with: .linearGradient(
                Gradient(colors: [Color(red: 1, green: 0.66, blue: 0.54), Color(red: 0.62, green: 0.25, blue: 0.4)]),
                startPoint: CGPoint(x: 0, y: size.height * 0.15), endPoint: CGPoint(x: 0, y: size.height * 0.75)))
            ctx.fill(shape(Self.front), with: .color(Color(red: 0.2, green: 0.09, blue: 0.24)))
        }
        .accessibilityHidden(true)
    }
}
