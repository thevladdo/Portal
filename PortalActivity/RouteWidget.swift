import ActivityKit
import SwiftUI
import WidgetKit

@main
struct RouteWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RouteAttributes.self) { context in
            RouteCard(reading: Reading(context))
        } dynamicIsland: { context in
            let reading = Reading(context)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { ring(reading).frame(width: 40, height: 40) }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(verbatim: reading.figure).font(.portalNumber(30)).lineLimit(1).minimumScaleFactor(0.5)
                }
                DynamicIslandExpandedRegion(.center) { Text(reading.title).font(.subheadline.weight(.semibold)).lineLimit(1) }
                DynamicIslandExpandedRegion(.bottom) { Text(reading.status).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
            } compactLeading: {
                ring(reading).frame(width: 24, height: 24)
            } compactTrailing: {
                Text(verbatim: reading.figure).font(.portalNumber(15)).foregroundStyle(reading.light == .red ? Color.orange : .white)
            } minimal: {
                ring(reading).frame(width: 22, height: 22)
            }
        }
        .supplementalActivityFamilies([.small])
    }
    private func ring(_ reading: Reading) -> some View {
        DotRing(progress: reading.progress, hollow: reading.estimated, count: 16, dot: 1.1)
            .foregroundStyle(reading.light == .red ? Color.orange : .white)
    }
}

/// What a state says at the moment it is drawn.
private struct Reading {
    let title: String, figure: String, status: String
    /// The Lock Screen has room for what the average measures.
    let detail: String
    let light: PortalLight
    let progress: Double?
    let estimated: Bool
    let kilometres: String?
    let started: Date?

    init(_ context: ActivityViewContext<RouteAttributes>) {
        let state = context.state
        func number(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1))) }
        // The stale date also falls when a banner expires, so the view hides it even if no update arrives.
        let banner = (state.bannerUntil ?? .distantFuture) > .now ? state.banner : nil
        let gpsStale = context.isStale && (state.sample.map { $0.addingTimeInterval(15) <= .now } ?? true)
        let waiting = gpsStale || state.average == nil
        let dashboard = state.calibrated == true
        let inside = state.inSection == true
        estimated = state.estimated == true
        progress = waiting ? nil : state.progress
        kilometres = waiting ? nil : state.meters.map { number($0 / 1000) + " km" }
        started = waiting ? nil : state.started

        if let banner, let closed = state.bannerAverage {
            // Leaving a section: its final average is the news.
            title = banner
            figure = number(closed)
            status = String(localized: "media della tratta")
            detail = status
            light = .idle
            return
        }
        title = state.title ?? context.attributes.name
        figure = waiting ? "—" : state.average.map(number) ?? "—"
        // Whole sentences per scale: word order differs between languages.
        if let banner {
            status = banner
        } else if state.parked == true {
            status = String(localized: "Partiamo sopra i 10 km/h")
        } else if waiting {
            status = String(localized: "Aspettiamo il GPS")
        } else if state.above {
            status = String(localized: "Media oltre 130")
        } else if estimated {
            status =
                dashboard ? String(localized: "Senza GPS · media cruscotto stimata") : String(localized: "Senza GPS · media GPS stimata")
        } else if inside, let remaining = state.remaining {
            status = String(localized: "mancano \(number(remaining / 1000)) km")
        } else {
            status = dashboard ? String(localized: "Media cruscotto") : String(localized: "Media GPS")
        }
        detail =
            banner == nil && !waiting && !state.above && !estimated && inside
            ? (dashboard
                ? String(localized: "In tratta · media cruscotto dall’ingresso") : String(localized: "In tratta · media GPS dall’ingresso"))
            : status
        light = waiting ? .idle : state.above ? .red : estimated ? .tunnel : .calm
    }
}

private struct RouteCard: View {
    let reading: Reading
    @Environment(\.activityFamily) private var family
    var body: some View {
        let small = family == .small
        VStack(alignment: .leading, spacing: small ? 2 : 8) {
            Text(reading.title).font(small ? .caption.weight(.semibold) : .subheadline.weight(.semibold)).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if small {
                Text(verbatim: reading.figure).font(.portalNumber(40)).minimumScaleFactor(0.5)
            } else {
                HStack(alignment: .bottom) {
                    PortalFigure(text: reading.figure, size: 64)
                    Spacer(minLength: 12)
                    VStack(alignment: .trailing, spacing: 2) {
                        if let kilometres = reading.kilometres { Text(verbatim: kilometres) }
                        if let started = reading.started {
                            Text(started, style: .timer).multilineTextAlignment(.trailing).frame(maxWidth: 90, alignment: .trailing)
                        }
                    }.font(.subheadline).monospacedDigit()
                }
            }
            Spacer(minLength: 0)
            Text(small ? reading.status : reading.detail).font(small ? .caption2.weight(.semibold) : .footnote.weight(.semibold))
                .minimumScaleFactor(0.7)
        }
        .lineLimit(1).foregroundStyle(.white)
        .padding(.horizontal, small ? 12 : 20).padding(.vertical, small ? 10 : 18)
        .frame(maxWidth: .infinity, maxHeight: small ? .infinity : nil, alignment: .leading)
        // CarPlay draws the small family over its own background and ignores the tint: fill it in the content too.
        .background {
            GeometryReader { geo in
                LightField(light: reading.light, height: geo.size.height * (reading.light == .red ? 1.4 : 1.9), moving: false)
                    .background(Color(hex: 0x080B14))
                    .overlay {
                        // Text sits on the left: hold the light back there.
                        LinearGradient(
                            stops: [
                                .init(color: Color(hex: 0x05080F).opacity(0.62), location: 0),
                                .init(color: Color(hex: 0x05080F).opacity(0.34), location: 0.6),
                                .init(color: Color(hex: 0x05080F).opacity(0.1), location: 1),
                            ], startPoint: .leading, endPoint: .trailing)
                    }
            }
        }
        .environment(\.colorScheme, .dark)
        .activityBackgroundTint(Color(hex: 0x080B14)).activitySystemActionForegroundColor(.white)
    }
}
