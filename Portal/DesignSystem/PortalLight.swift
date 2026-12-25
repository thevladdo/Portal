import SwiftUI

// Shared with the Live Activity extension: colours, the light, the dotted ring and the numerals.

extension Color {
    fileprivate init(_ light: UInt32, _ dark: UInt32, _ lightAlpha: CGFloat = 1, _ darkAlpha: CGFloat = 1) {
        self.init(
            uiColor: UIColor { traits in
                let night = traits.userInterfaceStyle == .dark
                let hex = night ? dark : light
                return UIColor(
                    red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255,
                    alpha: night ? darkAlpha : lightAlpha)
            })
    }
    init(hex: UInt32) { self.init(hex, hex) }

    static let portalInk = Color(0x0B1020, 0xFFFFFF)
    static let portalSoft = Color(0x0B1020, 0xFFFFFF, 0.72, 0.70)
    static let portalGround = Color(0xFFFFFF, 0x05070D)
    static let portalPanel = Color(0xEEF1F6, 0x080B14)
    static let portalCard = Color(0xEEF1F6, 0x11151F)
    static let portalQuiet = Color(0xE6E9F0, 0x171B26)
    /// The strongest control on a page: white at night, ink by day.
    static let portalSolid = Color(0x0B1020, 0xFFFFFF)
    static let portalOnSolid = Color(0xFFFFFF, 0x070A12)
    static let portalCell = Color(0xFFFFFF, 0x05080F, 0.66, 0.46)
    static let portalHairline = Color(0x0B1020, 0xFFFFFF, 0.16, 0.24)
    static let portalLimit = Color(0xA65A00, 0xFFC46B)
    static let portalDanger = Color(0xC01F33, 0xFF8B8B)
}

extension Font {
    /// SF Pro a little wider than standard: the instrument-cluster numerals.
    static func portalNumber(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight).width(Font.Width(0.1))
    }
}

/// A figure whose decimals step back: «128,7» with a small «,7».
struct PortalFigure: View {
    let text: String
    let size: CGFloat
    var body: some View {
        let separator = Locale.current.decimalSeparator ?? "."
        let split = text.range(of: separator, options: .backwards)?.lowerBound ?? text.endIndex
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(verbatim: String(text[..<split])).font(.portalNumber(size)).tracking(-size * 0.04)
            Text(verbatim: String(text[split...])).font(.portalNumber(size * 0.48)).opacity(0.8)
        }
        .lineLimit(1).minimumScaleFactor(0.5)
        .accessibilityElement(children: .ignore).accessibilityLabel(text)
    }
}

/// What the light says: grey while idle, blue while measuring, red above 130, almost out in a tunnel.
enum PortalLight: Equatable {
    case idle, blue, calm, red, tunnel
    /// By day the same light is a tint: dark text stays readable over it.
    fileprivate func colors(day: Bool) -> (base: UInt32, low: UInt32, mid: UInt32, deep: UInt32) {
        switch self {
        case .blue: day ? (0xE2E59C, 0x9AD9DF, 0x6F9FF8, 0xAFC6FB) : (0xD9DD8A, 0x7FC3C9, 0x2F6DF0, 0x0E2F9A)
        case .calm: day ? (0xA9D2EC, 0x8DBBF3, 0x7CA6F7, 0xB7CCFB) : (0x7FB3D6, 0x4F8FD6, 0x1F52CF, 0x0D2A8C)
        case .red: day ? (0xFFD089, 0xFF9468, 0xF5727D, 0xF9BCC3) : (0xFFC46B, 0xFF6A3D, 0xD3263A, 0x5A0C22)
        case .idle: day ? (0xC9D2DE, 0xB4BFCE, 0xB9C3D1, 0xD5DCE6) : (0xC3CBD6, 0x7F8A9C, 0x3C4659, 0x1A2130)
        case .tunnel: day ? (0xB9C4B4, 0x9FB2C6, 0xA3B3D0, 0xC9D2E2) : (0x6F7A5C, 0x2F4A66, 0x152A5C, 0x0A1430)
        }
    }
    fileprivate var rise: CGFloat {
        switch self {
        case .blue, .calm: 1
        case .red: 1.25
        case .idle: 0.72
        case .tunnel: 0.55
        }
    }
    fileprivate var glow: CGFloat { self == .calm ? 0.16 : 0.64 * rise }
}

/// Curtains of light rising from the bottom edge. Every soft edge is a gradient, never a blur, so it stays cheap
/// for hours on a dashboard mount and also renders inside the Live Activity.
struct LightField: View {
    let light: PortalLight
    /// Height the light is drawn for; the view may be taller.
    let height: CGFloat
    /// Off inside the Live Activity, which draws still pictures.
    var moving = true
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduced
    // Left edge, width and height share of each curtain, on a 402 pt wide screen.
    private static let curtains: [(x: CGFloat, width: CGFloat, rise: CGFloat)] = [
        (-24, 78, 0.74), (66, 44, 1), (128, 40, 0.56), (196, 34, 0.80), (262, 40, 0.62), (312, 46, 1.06), (366, 70, 0.66),
    ]
    var body: some View {
        GeometryReader { geo in
            let colors = light.colors(day: scheme == .light)
            let low = Color(hex: colors.low), mid = Color(hex: colors.mid), deep = Color(hex: colors.deep), base = Color(hex: colors.base)
            let scale = geo.size.width / 402
            let alive = moving && !reduced && !ProcessInfo.processInfo.isLowPowerModeEnabled
            ZStack(alignment: .bottom) {
                Color.clear
                fade([(mid, 0), (deep, 0.40), (deep.opacity(0.45), 0.68), (deep.opacity(0), 1)])
                    .frame(height: height * 0.42 * light.rise)
                ForEach(Self.curtains.indices, id: \.self) { i in
                    let curtain = Self.curtains[i]
                    Curtain(
                        gradient: fade([
                            (low, 0), (mid, 0.30), (deep.opacity(0.92), 0.62), (deep.opacity(0.35), 0.84), (deep.opacity(0), 1),
                        ]), width: curtain.width * scale, softness: 15 * scale, sway: alive ? 3.6 + Double((i * 5) % 7) * 0.7 : nil,
                        drift: (i.isMultiple(of: 2) ? 13 : -16) * scale
                    )
                    .frame(height: height * curtain.rise * light.rise * 0.82)
                    .offset(x: (curtain.x + curtain.width / 2 - 201) * scale)
                }
                fade([(base, 0), (low.opacity(0.85), 0.42), (low.opacity(0.28), 0.74), (low.opacity(0), 1)])
                    .frame(height: 150 * light.glow)
                Curtain(gradient: fade([(mid, 0), (mid.opacity(0.7), 0.5), (mid.opacity(0), 1)]), width: 150 * scale, softness: 34 * scale)
                    .frame(height: 170 * light.glow).offset(x: 34 * scale).opacity(0.8)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
            .clipped()
        }
        .id(light).transition(LightRise())
        .allowsHitTesting(false).accessibilityHidden(true)
    }
    private func fade(_ stops: [(Color, CGFloat)]) -> LinearGradient {
        LinearGradient(stops: stops.map { .init(color: $0.0, location: $0.1) }, startPoint: .bottom, endPoint: .top)
    }
}

/// A new light grows from the floor over the old one.
private struct LightRise: Transition {
    static let properties = TransitionProperties(hasMotion: true)
    func body(content: Content, phase: TransitionPhase) -> some View {
        content.opacity(phase.isIdentity ? 1 : 0).scaleEffect(y: phase == .willAppear ? 0.45 : 1, anchor: .bottom)
    }
}

private struct Curtain: View {
    let gradient: LinearGradient
    let width: CGFloat, softness: CGFloat
    /// Seconds of one breath; nil keeps it still.
    var sway: Double? = nil
    var drift: CGFloat = 0
    @State private var low = false
    @State private var aside = false
    var body: some View {
        // The profile of a sharp band after a Gaussian blur, written as gradient stops.
        let reach = width / 2 + softness * 2.4
        let stops = (0...16).map { i -> Gradient.Stop in
            let x = (CGFloat(i) / 8 - 1) * reach
            func edge(_ v: CGFloat) -> CGFloat { CGFloat(erf(Double(v / (softness * 1.4142)))) }
            return .init(color: .black.opacity(Double(edge(x + width / 2) - edge(x - width / 2)) / 2), location: CGFloat(i) / 16)
        }
        gradient
            .frame(width: reach * 2)
            .mask(LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing))
            .scaleEffect(y: low ? 0.74 : 1, anchor: .bottom)
            .opacity(low ? 0.52 : 0.78)
            .offset(x: aside ? drift : 0)
            .onAppear { breathe() }
            .onChange(of: sway) { breathe() }
    }
    private func breathe() {
        if let sway {
            withAnimation(.easeInOut(duration: sway).repeatForever(autoreverses: true)) { low = true }
            withAnimation(.easeInOut(duration: sway * 1.62).repeatForever(autoreverses: true)) { aside = true }
        } else {
            withAnimation(.easeOut(duration: 0.6)) {
                low = false; aside = false
            }
        }
    }
}

/// Dots that light up from the entry gantry to the exit one.
nonisolated struct DotRing: View, Animatable {
    /// Share of the section already driven; nil draws the plain ring.
    var progress: Double? = nil
    /// Hollow dots: the position is estimated.
    var hollow = false
    var count = 72
    var dot: CGFloat = 2.1
    var dim = 0.32
    /// Where a Reset sweep is, 0…1.
    var sweep: Double? = nil
    var animatableData: Double {
        get { progress ?? 0 }
        set { if progress != nil { progress = newValue } }
    }
    @MainActor var body: some View {
        Canvas { context, size in
            // The canvas overhangs the ring, so the halo of the leading dot is never cut.
            let radius = min(size.width, size.height) / 2 - overhang - dot * 1.3
            func disc(_ center: CGPoint, _ r: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
            }
            let head = progress.map { min(count - 1, Int($0 * Double(count))) }
            // The leading dot swells while the one behind it gives way, in the first quarter of its step.
            let swell = progress.map { head == 0 ? 1 : min(1, max(0, ($0 * Double(count) - Double(head ?? 0)) * 4)) } ?? 1
            for i in 0..<count {
                let share = Double(i) / Double(count)
                let angle = share * 2 * .pi - .pi / 2
                let point = CGPoint(x: size.width / 2 + radius * cos(angle), y: size.height / 2 + radius * sin(angle))
                let lit = head.map { i < $0 } ?? false
                let wave = sweep.map { max(0, 1 - abs(share - $0) / 0.1) } ?? 0
                let lead = i == head ? swell : lit && i + 1 == head ? 1 - swell : 0
                if lead > 0 {
                    context.opacity = 0.18 * lead
                    context.fill(disc(point, dot * 5.2 * lead), with: .foreground)
                }
                context.opacity = lit ? 1 : dim + (1 - dim) * max(wave, lead)
                if lit, hollow, wave == 0, lead == 0 {
                    context.stroke(disc(point, dot * 1.25), with: .foreground, lineWidth: dot * 0.55)
                } else {
                    let rest = lit ? 1.3 : 0.78
                    context.fill(disc(point, dot * max(rest + wave * 0.9, rest + (2.6 - rest) * lead)), with: .foreground)
                }
            }
        }
        .padding(-overhang)
        .accessibilityHidden(true)
    }
    private var overhang: CGFloat { dot * 4 }
}
