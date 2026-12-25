import SwiftUI

enum RingBounds: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = nextValue() ?? value }
}

private struct IconTurn: Equatable { let theme: PortalTheme, guide: Bool }
private enum Screen: Equatable { case launch, onboarding, greeting, guide }

/// Onboarding, greeting and Guida are one scene: the same light and the same ring, with different words in it.
struct PortalRoot: View {
    let session: LocationSession
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage("portal.onboarded") private var onboarded = false
    @AppStorage("portal.name") private var name = ""
    @AppStorage("portal.theme") private var theme = PortalTheme.system
    @State private var screen: Screen = .launch
    @State private var initialized = false
    @State private var greeting = ""
    @State private var greetingVisible = false
    /// How much of the ring is lit before Guida takes over; nil hands the ring to the measurement.
    @State private var progress: Double? = 0
    @State private var ringCenter = CGPoint.zero
    @AccessibilityFocusState private var greetingFocus: Bool

    var body: some View {
        GuideView(
            session: session, presented: screen == .guide, interactive: screen == .guide, intro: progress, replay: demo,
            onboarding: { show(.onboarding) }
        )
        .disabled(screen != .guide)
        .accessibilityElement(children: .contain)
        .accessibilityHidden(screen != .guide)
        .allowsHitTesting(screen == .guide)
        .overlayPreferenceValue(RingBounds.self) { target in
            GeometryReader { geo in
                let ring = target.map { geo[$0] } ?? .zero
                let origin = geo.frame(in: .global).origin
                Group {
                    if screen == .onboarding {
                        OnboardingView(
                            session: session, ring: ring, progress: Binding(get: { progress ?? 0 }, set: { progress = $0 })
                        ) {
                            onboarded = true
                            show(.greeting)
                        }
                        .transition(.opacity)
                    } else if screen == .greeting {
                        welcome(width: ring.width * 0.76).position(x: ring.midX, y: ring.midY)
                            .contentShape(.rect).onTapGesture { show(.guide) }
                            // The camera goes through the greeting and finds the measurement behind it.
                            .transition(
                                .asymmetric(
                                    insertion: .identity,
                                    removal: AnyTransition(
                                        FocusPull(
                                            depth: 0.35, anchor: UnitPoint(x: ring.midX / geo.size.width, y: ring.midY / geo.size.height)
                                        ))))
                    }
                }
                .onChange(of: ring, initial: true) { ringCenter = CGPoint(x: origin.x + ring.midX, y: origin.y + ring.midY) }
            }
        }
        .ignoresSafeArea(screen == .onboarding ? .keyboard : [], edges: .bottom)
        .onAppear {
            guard !initialized else { return }
            initialized = true
            theme.apply()
            // A drive under way needs its numbers, not a greeting.
            show(!onboarded ? .onboarding : session.trip != nil ? .guide : .greeting)
            #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--show-onboarding") { show(.onboarding) }
            #endif
        }
        .onChange(of: theme) { _, theme in theme.apply(from: ringCenter) }
        // In the onboarding the icon waits for the end: trying the themes must not raise an alert each time.
        .task(id: IconTurn(theme: theme, guide: screen == .guide)) {
            guard screen == .guide else { return }
            do {
                try await Task.sleep(for: .milliseconds(900))
                await theme.applyIcon()
            } catch {}
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background && screen == .greeting { show(.guide) }
        }
        .task(id: screen) {
            guard screen == .greeting else { return }
            withAnimation(.portalArrive(0.9)) { greetingVisible = true }
            withAnimation(.easeInOut(duration: reduced ? 0.2 : 1.5)) { progress = 1 }
            greetingFocus = true
            do {
                try await Task.sleep(for: .milliseconds(2100))
                show(.guide)
            } catch {}
        }
    }

    // Centred in the ring, where the average will be.
    private func welcome(width: CGFloat) -> some View {
        VStack(spacing: 8) {
            Text(greeting).font(name.isEmpty ? .system(size: 34, weight: .semibold) : .headline.weight(.medium))
                .foregroundStyle(name.isEmpty ? Color.portalInk : .portalSoft)
            if !name.isEmpty { Text(name).font(.system(size: 50, weight: .semibold)).tracking(-1.2) }
        }
        .foregroundStyle(Color.portalInk).lineLimit(1).minimumScaleFactor(0.45).multilineTextAlignment(.center).frame(width: width)
        .opacity(greetingVisible ? 1 : 0).blur(radius: greetingVisible || reduced ? 0 : 8)
        .scaleEffect(greetingVisible || reduced ? 1 : 0.94)
        .accessibilityElement(children: .combine).accessibilityFocused($greetingFocus)
    }

    private func show(_ next: Screen) {
        switch next {
        case .launch: break
        case .onboarding:
            progress = 0
            withAnimation(.easeInOut(duration: 0.4)) { screen = .onboarding }
        case .greeting:
            greeting = portalGreeting(hour: Calendar.autoupdatingCurrent.component(.hour, from: .now))
            greetingVisible = false
            withAnimation(.easeInOut(duration: 0.4)) { screen = .greeting }
        case .guide:
            withAnimation(reduced ? .easeInOut(duration: 0.2) : .portalCamera) {
                screen = .guide
                progress = nil
            }
        }
    }
    private func demo() {
        #if DEBUG
            session.startDemo()
        #endif
    }
}
