import CoreLocation

enum MeasurementMode: String, Codable {
    case manual, automatic
}

struct Reading: Codable, Equatable {
    let time: Date
    let latitude: Double, longitude: Double, accuracy: Double

    init(_ fix: CLLocation) {
        time = fix.timestamp
        latitude = fix.coordinate.latitude
        longitude = fix.coordinate.longitude
        accuracy = fix.horizontalAccuracy
    }
    var location: CLLocation { CLLocation(latitude: latitude, longitude: longitude) }
}

struct IntervalResult: Codable {
    let start: Date, end: Date
    let meters: Double
    let measured: Bool
    var resetEvent: UUID? = nil
    var duration: TimeInterval { max(0, end.timeIntervalSince(start)) }
    var average: Double? {
        guard measured else { return nil }
        return duration > 0 ? meters * 3.6 / duration : 0
    }
}

struct Trip: Codable {
    let start: Date
    private(set) var intervalStart: Date
    private(set) var totalMeters = 0.0, intervalMeters = 0.0
    private(set) var intervals: [IntervalResult] = []
    private(set) var lastFix: Date?
    private(set) var interrupted = false
    private(set) var partial = false
    private(set) var hasIntervalFix = false
    var mode: MeasurementMode?
    var automaticSessionID: UUID?
    var completedRoutes: [RouteResult]?
    var route: RouteMeasure?
    // Manual mode: the stretch since the last Reset drives the 130 alert and the Live Activity.
    var pace: RouteMeasure?
    /// Started by CarPlay and still under 10 km/h: nothing is measured until `depart`.
    var parked: Bool?
    private var anchor: Reading?
    private var previous: Reading?

    init(start: Date) { self.start = start; intervalStart = start }

    /// When the measurement began: later than `start` if the car stood still first.
    var began: Date { intervals.first?.start ?? intervalStart }

    mutating func depart(at date: Date) {
        parked = nil
        intervalStart = date
    }

    mutating func interrupt() {
        if lastFix != nil { partial = true }
        interrupted = true
        route?.interrupt()
        pace?.interrupt()
        anchor = nil
        previous = nil
    }

    // A relaunch keeps distance and alert state; the next fix's gap decides whether the trip was interrupted.
    mutating func suspend() { interrupted = true }

    mutating func ingest(_ point: Reading, now: Date) {
        guard point.time >= intervalStart, point.time <= now.addingTimeInterval(1),
            point.time > (lastFix ?? .distantPast)
        else { return }
        guard point.accuracy >= 0, point.accuracy <= 40,
            CLLocationCoordinate2DIsValid(point.location.coordinate)
        else {
            interrupt()
            return
        }
        let gap = point.time.timeIntervalSince(lastFix ?? point.time)
        // A tunnel or a relaunch by iOS: a stretch that could have been driven (≤ 252 km/h, ≤ 10 min) is credited,
        // otherwise the average would read lower than the Tutor's. Anything else is a real interruption.
        if gap > 15, !(anchor.map { gap <= 600 && point.location.distance(from: $0.location) <= gap * 70 } ?? false) {
            interrupt()
        }
        // Inside a known section a gap is measured along its line, because tunnels are often curved.
        let along = gap > 8 ? anchor.flatMap { route?.section?.distance(from: $0, to: point) } : nil
        if let previous {
            let jump = point.location.distance(from: previous.location)
            guard gap > 0, jump <= gap * 85 + point.accuracy + previous.accuracy else {
                // Keep the preceding anchor so a single outlier cannot relocate the trip.
                interrupted = true
                route?.interrupt()
                pace?.interrupt()
                return
            }
        }
        if let anchor {
            let distance = along ?? point.location.distance(from: anchor.location)
            // Accumulate small movements against the same anchor to suppress stationary jitter.
            if distance >= max(3, (point.accuracy + anchor.accuracy) * 0.5) {
                totalMeters += distance
                // A reset between two fixes splits that segment at its timestamp.
                let segmentTime = point.time.timeIntervalSince(anchor.time)
                if let entry = route?.start, entry > anchor.time, entry < point.time {
                    route?.initialMeters += distance * entry.timeIntervalSince(anchor.time) / segmentTime
                }
                let intervalTime = point.time.timeIntervalSince(max(intervalStart, anchor.time))
                intervalMeters += distance * min(1, max(0, intervalTime / segmentTime))
                self.anchor = point
            }
        } else {
            anchor = point
        }
        previous = point
        lastFix = point.time
        hasIntervalFix = true
        interrupted = false
    }

    /// Metres probably driven since the last fix while GPS is missing (a tunnel), at the last measured speed in m/s.
    func estimatedMeters(at date: Date, speed: Double?) -> Double? {
        guard !interrupted, let lastFix, let speed, speed >= 3 else { return nil }
        let gap = date.timeIntervalSince(lastFix)
        return gap > 3 && gap <= 600 ? speed * gap : nil
    }

    func interval(at date: Date) -> IntervalResult {
        IntervalResult(start: intervalStart, end: date, meters: intervalMeters, measured: hasIntervalFix || !intervals.isEmpty)
    }

    @discardableResult
    mutating func reset(at date: Date, event: UUID) -> Bool {
        guard parked != true, date >= intervalStart, !intervals.contains(where: { $0.resetEvent == event }),
            intervals.isEmpty || date.timeIntervalSince(intervalStart) >= 0.3
        else { return false }
        var closed = interval(at: date)
        closed.resetEvent = event
        intervals.append(closed)
        intervalStart = date
        intervalMeters = 0
        hasIntervalFix = false
        if mode == .manual { pace = RouteMeasure(start: date, initialMeters: totalMeters) }
        return true
    }
}

struct RouteMeasure: Codable {
    var id = UUID()
    let start: Date
    var initialMeters: Double
    var sectionID: String? = nil
    var title: String? = nil
    // Gates captured at entry, so a catalog update or relaunch cannot move this section's exit.
    var section: RouteCatalog.Section? = nil
    private(set) var sampleTime: Date?
    private(set) var average: Double?
    private(set) var aboveSince: Date?
    private(set) var notified = false
    mutating func interrupt() { aboveSince = nil; notified = false; sampleTime = nil; average = nil }
    mutating func sample(totalMeters: Double, at time: Date, alertMinutes: Int = 5) -> Bool {
        guard time > start, time > (sampleTime ?? .distantPast) else { return false }
        if let last = sampleTime, time.timeIntervalSince(last) > 15 { interrupt() }
        sampleTime = time
        let value = max(0, totalMeters - initialMeters) * 3.6 / time.timeIntervalSince(start)
        average = value
        guard value > 130 else { aboveSince = nil; notified = false; return false }
        if aboveSince == nil { aboveSince = time }
        guard !notified, let aboveSince, time.timeIntervalSince(aboveSince) >= Double(min(60, max(1, alertMinutes))) * 60 else {
            return false
        }
        notified = true
        return true
    }
}
