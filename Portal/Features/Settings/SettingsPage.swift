import SwiftUI

/// A page made of cards three points apart.
struct SettingsPage<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 3, content: content).padding(.horizontal, 8).padding(.vertical, 12) }
            .scrollDismissesKeyboard(.interactively)
            .portalPage()
    }
}

/// A page that opens with a panel of light and continues with cards.
struct HeroPage<Hero: View, Content: View>: View {
    var light = PortalLight.calm
    /// Height of the panel below the navigation bar.
    let height: CGFloat
    @ViewBuilder let hero: () -> Hero
    @ViewBuilder let content: () -> Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 3) {
                HeroPanel(light: light, height: height, content: hero)
                VStack(alignment: .leading, spacing: 3, content: content).padding(.horizontal, 8)
            }
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .portalPage()
    }
}

struct HeroPanel<Content: View>: View {
    let light: PortalLight
    let height: CGFloat
    @ViewBuilder let content: () -> Content
    var body: some View {
        content()
            .frame(maxWidth: .infinity, minHeight: height, alignment: .topLeading)
            .background(alignment: .bottom) {
                // Reaches far above the bar, so pulling the page down never shows an edge.
                LightField(light: light, height: height + 116)
                    .background(Color.portalPanel)
                    .clipShape(.rect(bottomLeadingRadius: 46, bottomTrailingRadius: 46, style: .continuous))
                    .padding(.top, -700)
            }
            .foregroundStyle(Color.portalInk)
    }
}

/// Back arrow for pages opened as overlays or sheets, where iOS shows none.
func backButton(_ action: @escaping () -> Void) -> some ToolbarContent {
    ToolbarItem(placement: .topBarLeading) { Button("Indietro", systemImage: "chevron.backward", action: action) }
}

extension View {
    fileprivate func portalPage() -> some View {
        background(Color.portalGround.ignoresSafeArea())
            .foregroundStyle(Color.portalInk).tint(.portalInk)
            .navigationBarTitleDisplayMode(.inline)
    }
    /// A swipe from the left edge closes a page opened over the Guida, as the back arrow does.
    func swipeBack(_ action: @escaping () -> Void) -> some View {
        simultaneousGesture(
            DragGesture(minimumDistance: 20, coordinateSpace: .global).onEnded { drag in
                if drag.startLocation.x < 40, drag.translation.width > 90, abs(drag.translation.height) < drag.translation.width {
                    action()
                }
            })
    }
    /// Card surface; neighbours in a grid pass tighter inner corners.
    func portalCard(_ corners: RectangleCornerRadii = .init(topLeading: 30, bottomLeading: 30, bottomTrailing: 30, topTrailing: 30))
        -> some View
    {
        background(Color.portalCard, in: .rect(cornerRadii: corners, style: .continuous))
    }
}

@MainActor func settingsGroup<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 14, content: content).frame(maxWidth: .infinity, alignment: .leading)
        .padding(20).portalCard()
}

/// Outlined round icon used by rows and tiles.
struct PortalIcon: View {
    let name: String
    init(_ name: String) { self.name = name }
    var body: some View {
        Group {
            if name == Self.gantry {
                Gantry().stroke(style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)).frame(width: 17, height: 15)
            } else {
                Image(systemName: name).font(.system(size: 17))
            }
        }
        .frame(width: 46, height: 46)
        .overlay { Circle().strokeBorder(Color.portalHairline, lineWidth: 1) }
        .accessibilityHidden(true)
    }
    static let gantry = "portal.gantry"
}

/// SF Symbols has no motorway gantry.
struct Gantry: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            for x in [0.32, 0.68] {
                p.move(to: CGPoint(x: r.minX + r.width * x, y: r.minY))
                p.addLine(to: CGPoint(x: r.minX + r.width * x, y: r.minY + r.height * 0.3))
            }
        }
    }
}

struct SettingsRow<Trailing: View>: View {
    let title: LocalizedStringKey, icon: String
    @ViewBuilder let trailing: () -> Trailing
    init(_ title: LocalizedStringKey, icon: String, @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }) {
        self.title = title; self.icon = icon; self.trailing = trailing
    }
    var body: some View {
        HStack(spacing: 14) {
            PortalIcon(icon)
            Text(title).font(.body.weight(.medium)).multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            trailing().font(.subheadline).foregroundStyle(Color.portalSoft).lineLimit(1)
        }
        .frame(minHeight: 52).contentShape(.rect)
    }
}
struct PortalChevron: View {
    var body: some View {
        Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Color.portalSoft).accessibilityHidden(true)
    }
}

/// White track with an ink knob, readable over every card.
struct PortalToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 14) {
            configuration.label.frame(maxWidth: .infinity, alignment: .leading)
            Capsule().fill(configuration.isOn ? Color.portalSolid : Color.portalInk.opacity(0.2))
                .frame(width: 58, height: 34)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle().fill(configuration.isOn ? Color.portalOnSolid : .white).padding(3)
                }
                .animation(.spring(duration: 0.38, bounce: 0.3), value: configuration.isOn)
        }
        .contentShape(.rect)
        .onTapGesture { configuration.isOn.toggle() }
        .sensoryFeedback(.selection, trigger: configuration.isOn)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

/// Title and explanation of a switch.
func settingLabel(_ title: LocalizedStringKey, _ note: LocalizedStringKey? = nil) -> some View {
    VStack(alignment: .leading, spacing: 3) {
        Text(title).font(.body.weight(.medium))
        if let note { Text(note).font(.footnote).foregroundStyle(Color.portalSoft).fixedSize(horizontal: false, vertical: true) }
    }
}

/// Light caption over a figure, in a translucent cell: the pair sits on the brightest part of the light.
struct PortalCell: View {
    let title: LocalizedStringKey
    let value: String
    var unit = ""
    var size: CGFloat = 28
    var corners: RectangleCornerRadii
    var stretch = false
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.footnote.weight(.medium)).foregroundStyle(Color.portalSoft).lineLimit(1).minimumScaleFactor(0.7)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                // Only clocks tick every second: their digits must not shift.
                Text(verbatim: value).font(
                    value.contains(":") ? .portalNumber(size, weight: .medium).monospacedDigit() : .portalNumber(size, weight: .medium))
                if !unit.isEmpty { Text(verbatim: unit).font(.subheadline.weight(.medium)).opacity(0.75) }
            }.lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: stretch ? .infinity : nil, alignment: .leading)
        .background(Color.portalCell, in: .rect(cornerRadii: corners, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
extension RectangleCornerRadii {
    static let portalLeading = Self(topLeading: 30, bottomLeading: 30, bottomTrailing: 10, topTrailing: 10)
    static let portalTrailing = Self(topLeading: 10, bottomLeading: 10, bottomTrailing: 30, topTrailing: 30)
    static let portalMiddle = Self(topLeading: 10, bottomLeading: 10, bottomTrailing: 10, topTrailing: 10)
}
