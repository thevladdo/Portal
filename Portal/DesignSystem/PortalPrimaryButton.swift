import SwiftUI

/// The one strong control on a page.
struct PortalPrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var height: CGFloat = 66
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(height >= 60 ? .title3.weight(.semibold) : .callout.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(Color.portalOnSolid)
            .padding(.horizontal, 16).frame(maxWidth: .infinity).frame(minHeight: height)
            .background(Color.portalSolid, in: .capsule)
            .opacity(enabled ? 1 : 0.38)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(
                configuration.isPressed ? .easeOut(duration: 0.12) : .spring(duration: 0.42, bounce: 0.35), value: configuration.isPressed
            )
            .contentShape(.capsule)
    }
}

/// Secondary controls beside or under the primary one.
struct PortalQuietButton: ButtonStyle {
    var height: CGFloat = 48
    var plain = false, wide = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
            .foregroundStyle(configuration.role == .destructive ? Color.portalDanger : .portalInk)
            .padding(.horizontal, wide ? 10 : 18).frame(maxWidth: wide ? .infinity : nil).frame(minHeight: height)
            .background(plain ? Color.clear : .portalQuiet, in: .capsule)
            .scaleEffect(configuration.isPressed ? 0.95 : 1).opacity(configuration.isPressed ? 0.8 : 1)
            .animation(
                configuration.isPressed ? .easeOut(duration: 0.12) : .spring(duration: 0.42, bounce: 0.35), value: configuration.isPressed
            )
            .contentShape(.capsule)
    }
}

/// Cards, rows and small round controls give under the finger.
struct PortalPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduced ? 0.965 : 1).opacity(configuration.isPressed ? 0.8 : 1)
            .animation(
                configuration.isPressed ? .easeOut(duration: 0.12) : .spring(duration: 0.42, bounce: 0.35), value: configuration.isPressed)
    }
}
