import SwiftUI

struct SummaryPage: View {
    let item: TripSummary
    @Environment(Garage.self) private var garage
    @State private var detail: Detail?
    /// The figures roll up and the bars draw themselves once, when the page opens.
    @State private var drawn = false
    @Environment(\.accessibilityReduceMotion) private var reduced

    private struct Detail: Identifiable {
        let id = UUID()
        let title: String
        let interval: IntervalResult
        let partial: Bool
    }
    private var calibrated: Bool { garage.current.displayLine != nil }
    private func number(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1))) }
    private func dashboard(_ reading: IntervalResult) -> String { reading.average.map { number(garage.current.displayed($0)) } ?? "—" }
    private func gps(_ reading: IntervalResult) -> String { reading.average.map(number) ?? "—" }
    private func time(_ reading: IntervalResult) -> String {
        Duration.seconds(reading.duration.rounded()).formatted(
            .time(pattern: reading.duration >= 3600 ? .hourMinuteSecond : .minuteSecond(padMinuteToLength: 2)))
    }
    private func distance(_ reading: IntervalResult) -> String { number(reading.meters / 1000) }

    var body: some View {
        HeroPage(height: 232) {
            VStack(alignment: .leading, spacing: 14) {
                let day = historyDayTitle(item.total.start, now: .now, calendar: portalCalendar())
                Text(
                    "\(day), \(item.total.start.formatted(date: .omitted, time: .shortened)) · \(item.mode == .automatic ? String(localized: "Automatica Tutor") : String(localized: "Manuale"))"
                ).font(.subheadline.weight(.medium)).foregroundStyle(Color.portalSoft)
                HStack(alignment: .bottom) {
                    figure(calibrated ? "media cruscotto" : "media GPS", dashboard(item.total), size: 88)
                    Spacer(minLength: 12)
                    if calibrated { figure("media GPS", gps(item.total), size: 32, trailing: true) }
                }
                if item.partial { Label("Percorso parziale", systemImage: "location.slash").font(.footnote.weight(.medium)) }
            }
            .padding(.horizontal, 24).padding(.top, 24).padding(.bottom, 32)
        } content: {
            HStack(spacing: 3) {
                tile("Distanza", distance(item.total), unit: "km")
                tile("Tempo", time(item.total))
            }
            if !item.routes.isEmpty {
                settingsGroup {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Tratte").font(.headline).accessibilityAddTraits(.isHeader)
                        Spacer()
                        Text("limite 130 reali").font(.footnote).foregroundStyle(Color.portalLimit)
                    }
                    ForEach(item.routes.indices, id: \.self) { i in
                        let route = item.routes[i]
                        Button {
                            detail = Detail(title: route.name, interval: route.interval, partial: route.partial)
                        } label: {
                            section(route, at: i)
                        }.buttonStyle(PortalPress())
                    }
                }
            }
            if !item.intervals.isEmpty {
                settingsGroup {
                    Text("Tra un Reset e l’altro").font(.headline).accessibilityAddTraits(.isHeader)
                    ForEach(item.intervals.indices, id: \.self) { i in
                        let interval = item.intervals[i]
                        Button {
                            detail = Detail(title: String(localized: "Intervallo dal Reset"), interval: interval, partial: false)
                        } label: {
                            HStack(spacing: 14) {
                                PortalIcon("arrow.counterclockwise")
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(interval.start.formatted(date: .omitted, time: .shortened)).font(.callout.weight(.semibold))
                                    Text("\(distance(interval)) km · \(time(interval))").font(.footnote).foregroundStyle(Color.portalSoft)
                                }
                                Spacer(minLength: 8)
                                Text(verbatim: dashboard(interval)).font(.portalNumber(22, weight: .medium))
                                PortalChevron()
                            }.contentShape(.rect)
                        }
                        .buttonStyle(PortalPress()).accessibilityIdentifier("closedInterval")
                    }
                }
            }
        }
        .onAppear { drawn = true }
        .navigationTitle("Riepilogo")
        .sheet(item: $detail) { shown in
            NavigationStack {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 3) {
                        tile(calibrated ? "Velocità cruscotto" : "Velocità GPS", dashboard(shown.interval))
                        if calibrated { tile("Velocità GPS", gps(shown.interval)) }
                    }
                    HStack(spacing: 3) {
                        tile("Distanza", distance(shown.interval), unit: "km")
                        tile("Tempo", time(shown.interval))
                    }
                    if shown.partial {
                        Label("Tratta parziale", systemImage: "location.slash").font(.footnote).foregroundStyle(Color.portalSoft)
                            .padding(16)
                    }
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Color.portalInk).padding(.horizontal, 8).padding(.top, 8)
                .navigationTitle(shown.title).navigationBarTitleDisplayMode(.inline)
                .toolbar { backButton { detail = nil } }
            }
            .tint(.portalInk).presentationDetents([.medium])
        }
    }

    private func figure(_ caption: LocalizedStringKey, _ value: String, size: CGFloat, trailing: Bool = false) -> some View {
        VStack(alignment: trailing ? .trailing : .leading, spacing: 8) {
            let shown = drawn || value == "—" ? value : number(0)
            Group {
                if trailing {
                    Text(verbatim: shown).font(.portalNumber(size, weight: .medium))
                } else {
                    PortalFigure(text: shown, size: size)
                }
            }
            .contentTransition(.numericText()).animation(reduced ? nil : .portalArrive(1.1), value: drawn)
            Text(caption).font(.subheadline).foregroundStyle(Color.portalInk.opacity(0.9))
        }
        .accessibilityElement(children: .combine)
    }
    private func tile(_ title: LocalizedStringKey, _ value: String, unit: String = "") -> some View {
        VStack(alignment: .leading, spacing: 24) {
            Text(title).font(.footnote).foregroundStyle(Color.portalSoft)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(verbatim: value).font(.portalNumber(32, weight: .medium))
                if !unit.isEmpty { Text(verbatim: unit).font(.subheadline).opacity(0.75) }
            }.lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(20).portalCard()
        .accessibilityElement(children: .combine)
    }

    // The bar stays on real GPS speed, the one the Tutor compares with 130; the figure follows the chosen scale.
    private func section(_ route: RouteResult, at index: Int) -> some View {
        let low = 90.0, span = 60.0
        func share(_ speed: Double) -> Double { min(1, max(0, (speed - low) / span)) }
        let average = route.interval.average.map { drawn ? $0 : low }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(route.partial ? String(localized: "\(route.name) · parziale") : route.name).font(.callout.weight(.semibold))
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text(verbatim: dashboard(route.interval)).font(.portalNumber(22, weight: .medium))
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.portalInk.opacity(0.22)).frame(height: 1)
                    Capsule().fill(Color.portalLimit).frame(width: 2, height: 14).offset(x: geo.size.width * share(130) - 1)
                    if let average {
                        Capsule().fill(Color.portalInk).frame(width: geo.size.width * share(average), height: 1.5)
                        Circle().fill(Color.portalInk).frame(width: 10, height: 10).offset(x: geo.size.width * share(average) - 5)
                    }
                }.frame(maxHeight: .infinity)
                    .animation(reduced ? nil : .portalArrive(1).delay(0.2 + 0.07 * Double(min(index, 6))), value: drawn)
            }
            .frame(height: 16).accessibilityHidden(true)
            Text("\(distance(route.interval)) km · \(time(route.interval)) · \(gps(route.interval)) GPS").font(.footnote)
                .foregroundStyle(Color.portalSoft)
        }
        .padding(.vertical, 6).contentShape(.rect)
    }
}
