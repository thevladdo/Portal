import Foundation

/// Announces a recognisable gate about 1 km ahead, in the direction of travel, once per pass.
/// A gate the driver knows about but never hears announced is one to mark.
struct GateWatch {
    struct Notice: Equatable { let title: String, body: String }
    private var announced: [String: Date] = [:]

    mutating func check(_ fix: Reading, course: Double, routes: [RouteCatalog.Section], active: RouteCatalog.Section?) -> Notice? {
        guard (0...360).contains(course), fix.accuracy <= 25 else { return nil }
        announced = announced.filter { fix.time.timeIntervalSince($0.value) < 900 }
        func ahead(_ gate: RouteCatalog.Gate) -> Bool {
            let dx = (gate.longitude - fix.longitude) * 111_320 * cos(fix.latitude * .pi / 180)
            let dy = (gate.latitude - fix.latitude) * 111_320
            let distance = hypot(dx, dy)
            func gap(_ a: Double, _ b: Double) -> Double { abs((a - b + 540).truncatingRemainder(dividingBy: 360) - 180) }
            let toward = (atan2(dx, dy) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
            return (100...1000).contains(distance) && gap(course, toward) < 50 && gap(course, gate.bearing) < 50
        }
        func fresh(_ key: String) -> Bool {
            guard announced[key] == nil else { return false }
            announced[key] = fix.time
            return true
        }
        let ending = active.flatMap { ahead($0.exit) && fresh("exit:" + $0.id) ? $0 : nil }
        let starting = routes.first { $0.id != active?.id && ahead($0.entry) && fresh("entry:" + $0.id) }
        switch (ending, starting) {
        case let (end?, start?):
            return Notice(
                title: String(localized: "Fine tratta e inizio della successiva"),
                body: String(localized: "Tra 1 km: \(end.name), poi \(start.name)."))
        case let (end?, nil): return Notice(title: String(localized: "Fine tratta tra 1 km"), body: end.name)
        case let (nil, start?): return Notice(title: String(localized: "Inizio tratta tra 1 km"), body: start.name)
        default: return nil
        }
    }

    /// Seconds until `fix` crosses `gate` on its lane and in its direction, or nil when the gate is not just ahead.
    static func seconds(to gate: RouteCatalog.Gate, from fix: Reading, course: Double, speed: Double) -> Double? {
        guard speed > 3, (0...360).contains(course) else { return nil }
        let angle = gate.bearing * .pi / 180
        let x = (fix.longitude - gate.longitude) * 111_320 * cos(gate.latitude * .pi / 180)
        let y = (fix.latitude - gate.latitude) * 111_320
        let along = x * sin(angle) + y * cos(angle), side = x * cos(angle) - y * sin(angle)
        let heading = abs((course - gate.bearing + 540).truncatingRemainder(dividingBy: 360) - 180)
        guard along < 0, abs(side) <= 30, heading < 45 else { return nil }
        return -along / speed
    }

    /// "Entrata varco" or "Uscita varco", once per gate: on the last fix before the gate when it will be crossed
    /// within `lead` seconds (the next fix would arrive too late), otherwise on the fix that detects the crossing.
    mutating func gateEvent(
        before: RouteMeasure?, after: RouteMeasure?, fix: Reading, course: Double, speed: Double,
        routes: [RouteCatalog.Section], lead: Double = 1.5
    ) -> String? {
        announced = announced.filter { fix.time.timeIntervalSince($0.value) < 900 }
        func once(_ key: String) -> Bool {
            guard announced[key] == nil else { return false }
            announced[key] = fix.time
            return true
        }
        func soon(_ gate: RouteCatalog.Gate) -> Bool {
            Self.seconds(to: gate, from: fix, course: course, speed: speed).map { $0 <= lead } ?? false
        }
        var leaving = false, entering = false
        if let id = before?.sectionID, after?.id != before?.id { leaving = once("out:" + id) || leaving }
        if let id = after?.sectionID, after?.id != before?.id { entering = once("in:" + id) }
        if let section = after?.section, soon(section.exit) { leaving = once("out:" + section.id) || leaving }
        if after == nil || leaving, let next = routes.first(where: { $0.id != after?.sectionID && soon($0.entry) }) {
            entering = once("in:" + next.id) || entering
        }
        switch (leaving, entering) {
        case (true, true): return "Uscita e nuovo varco"
        case (true, false): return "Uscita varco"
        case (false, true): return "Entrata varco"
        default: return nil
        }
    }

    /// What the Live Activity shows for a gate event: the entry for 30 s, an exit for 60 s with the closed section's
    /// average (real GPS; the Live Activity converts it to the dashboard scale) so there is time to read it.
    struct Banner: Equatable {
        let text: String
        let seconds: TimeInterval
        let average: Double?
        /// `text` is also the event's identity; this is what the driver reads.
        var title: String {
            switch text {
            case "Uscita e nuovo varco": String(localized: "Fine e nuova tratta")
            case "Uscita varco": String(localized: "Fine tratta")
            default: String(localized: "Inizio tratta")
            }
        }
    }
    static func banner(for event: String, before: RouteMeasure?, now active: RouteMeasure?, closed: RouteResult?) -> Banner {
        guard event != "Entrata varco" else { return Banner(text: event, seconds: 30, average: nil) }
        // Announced just ahead of the exit gate the section is still open; at detection it is the last closed one.
        let average = active?.id == before?.id ? before?.average : closed?.interval.average
        return Banner(text: event, seconds: 60, average: average)
    }
}
