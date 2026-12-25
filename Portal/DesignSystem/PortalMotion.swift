import SwiftUI

// One camera for the whole app: pages push the scene behind them back, words and figures rack into focus,
// and everything arrives fast and settles slowly.

extension Animation {
    /// Arrivals: most of the way at once, then a long settle.
    static func portalArrive(_ duration: Double) -> Animation { .timingCurve(0.16, 1, 0.3, 1, duration: duration) }
    /// A camera move between two scenes: it leaves gently, crosses quickly and brakes for long.
    static let portalCamera = Animation.timingCurve(0.5, 0, 0.1, 1, duration: 0.62)
}

/// Rack focus: what leaves passes the lens out of focus while what arrives comes up from behind it.
struct FocusPull: Transition {
    static let properties = TransitionProperties(hasMotion: true)
    var depth: CGFloat = 0.08
    var travel: CGFloat = 0
    var anchor = UnitPoint.center
    func body(content: Content, phase: TransitionPhase) -> some View {
        content.opacity(phase.isIdentity ? 1 : 0).blur(radius: phase.isIdentity ? 0 : 12)
            .scaleEffect(1 + depth * phase.value, anchor: anchor).offset(y: -travel * phase.value)
    }
}

/// Gives its content `false` first and `true` once on screen: a drawing plays its entrance once.
/// With Reduce Motion it is there from the start.
struct Drawn<Content: View>: View {
    @ViewBuilder let content: (Bool) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var drawn = false
    var body: some View { content(drawn || reduced).onAppear { drawn = true } }
}

/// A stroke between two points that can be traced and also move to new ends.
struct Segment: Shape {
    var from: CGPoint, to: CGPoint
    var animatableData: AnimatablePair<CGPoint.AnimatableData, CGPoint.AnimatableData> {
        get { .init(from.animatableData, to.animatableData) }
        set { from.animatableData = newValue.first; to.animatableData = newValue.second }
    }
    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: from); p.addLine(to: to)
        }
    }
}
