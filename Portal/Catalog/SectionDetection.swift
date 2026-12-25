import Foundation

struct RouteResult: Codable {
    let name: String
    let interval: IntervalResult
    let partial: Bool
}

extension Trip {
    mutating func detect(in catalog: RouteCatalog, from previous: Reading, to current: Reading, previousMeters: Double) {
        guard mode == .automatic, current.time == lastFix else { return }
        func crossingTime(_ t: Double) -> Date { previous.time.addingTimeInterval(current.time.timeIntervalSince(previous.time) * t) }
        let segmentMeters = max(0, totalMeters - previousMeters)
        // No fixes for a while (a tunnel): gates are matched along the section line, assuming a steady speed.
        let gap = current.time.timeIntervalSince(previous.time)
        // The active section keeps the gates captured at its entry, whatever the catalog says now.
        if let route, let section = route.section ?? catalog.routes.first(where: { $0.id == route.sectionID }) {
            if let t = section.exit.crossing(previous, current) {
                closeRoute(at: crossingTime(t), meters: previousMeters + segmentMeters * t, partial: false)
            } else if gap > 8, let across = section.exitAcross(previous, current, seconds: gap) {
                closeRoute(at: crossingTime(across.fraction), meters: previousMeters + across.before, partial: false)
            } else if current.accuracy <= 18, previous.accuracy <= 18,
                !section.isOnRoute(previous), !section.isOnRoute(current)
            {
                // A missed exit or a motorway departure ends the identified section only.
                closeRoute(at: previous.time, meters: previousMeters, partial: true)
            }
        }
        guard route == nil else { return }
        for section in catalog.routes {
            if let t = section.entry.crossing(previous, current) {
                route = RouteMeasure(
                    start: crossingTime(t), initialMeters: previousMeters + segmentMeters * t,
                    sectionID: section.id, title: section.name, section: section)
                break
            }
            if gap > 8, let across = section.entryAcross(previous, current, seconds: gap) {
                // The section has run exactly `past` metres of its own line so far.
                route = RouteMeasure(
                    start: crossingTime(across.fraction), initialMeters: totalMeters - across.past,
                    sectionID: section.id, title: section.name, section: section)
                break
            }
        }
    }

    /// Share of the current section already driven, with `extra` metres estimated while GPS is missing.
    func sectionProgress(extra: Double = 0) -> Double? {
        guard let route, let length = route.section?.length, length > 0 else { return nil }
        return min(1, max(0, (totalMeters - route.initialMeters + extra) / length))
    }

    mutating func closeRoute(at time: Date, meters: Double, partial: Bool) {
        guard let route else { return }
        let interval = IntervalResult(
            start: route.start, end: time, meters: max(0, meters - route.initialMeters), measured: route.average != nil)
        if completedRoutes == nil { completedRoutes = [] }
        let result = RouteResult(
            name: route.title ?? String(localized: "Tratta manuale"), interval: interval, partial: partial || self.partial)
        completedRoutes?.append(result)
        self.route = nil
    }
}

extension RouteCatalog.Section {
    /// Entry gate passed with no GPS: share of the gap spent before the gate, and metres already driven on the section.
    func entryAcross(_ from: Reading, _ to: Reading, seconds: TimeInterval) -> (fraction: Double, past: Double)? {
        let a = entry.project(from), here = locate(to)
        let before = hypot(a.along, a.side)
        guard a.along < 0, abs(a.side) <= max(50, before * 0.5), here.offset <= 150, here.along > 0, here.along < length,
            before + here.along <= seconds * 70
        else { return nil }
        return (before / (before + here.along), here.along)
    }
    /// Exit gate passed with no GPS: share of the gap spent before the gate, and metres from the last fix to it.
    func exitAcross(_ from: Reading, _ to: Reading, seconds: TimeInterval) -> (fraction: Double, before: Double)? {
        let here = locate(from), b = exit.project(to)
        let before = max(0, length - here.along), past = hypot(b.along, b.side)
        guard here.offset <= 150, b.along >= 0, abs(b.side) <= max(50, past * 0.5), before + past > 0,
            before + past <= seconds * 70
        else { return nil }
        return (before / (before + past), before)
    }
}
