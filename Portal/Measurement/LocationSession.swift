import CoreLocation
import OSLog
import SwiftUI

@MainActor @Observable
final class LocationSession: NSObject, @preconcurrency CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private let preferences: UserDefaults
    let catalog: CatalogStore
    private var alerts: RouteAlerts!
    private var calibrating = false
    private(set) var speeds = SpeedWindow()
    private var gateFix: Reading?
    private var disconnectTask: Task<Void, Never>?
    private(set) var history: [TripSummary] = []
    @ObservationIgnored private let historyStore: HistoryStore
    private(set) var lastSummary: TripSummary?
    private(set) var awaitingCarPermission = false
    private let checkpoint = "portal.manualTrip.v1"
    private(set) var permission: CLAuthorizationStatus = .notDetermined
    private(set) var precise = false
    private(set) var trip: Trip?
    private(set) var restored = false
    private(set) var resetCount = 0
    private(set) var current: (speed: Double, time: Date)?
    private(set) var markedEntry: Reading?
    @ObservationIgnored private var markTrack: [Reading] = []
    @ObservationIgnored private var entryCourse = -1.0
    @ObservationIgnored private var lastLocation: CLLocation?
    @ObservationIgnored private var gateWatch = GateWatch()
    // Keeps the session alive in the background; recreated after a relaunch by `track()`.
    @ObservationIgnored private var backgroundSession: CLBackgroundActivitySession?
    // While GPS is missing (a tunnel) the Live Activity keeps an estimated average instead of freezing.
    @ObservationIgnored private var estimateTask: Task<Void, Never>?
    /// The last GPS speed in m/s, if it belongs to the last fix the trip accepted.
    var lastSpeed: Double? {
        guard let current, let fix = trip?.lastFix, abs(current.time.timeIntervalSince(fix)) <= 2 else { return nil }
        return current.speed / 3.6
    }
    #if DEBUG
        private(set) var isDemo = false
        private(set) var demoEntry: Date?
    #endif

    init(preferences: UserDefaults, catalog: CatalogStore = CatalogStore(), historyStore: HistoryStore = HistoryStore()) {
        self.preferences = preferences
        self.catalog = catalog
        self.historyStore = historyStore
        super.init()
        preferences.register(defaults: ["portal.alertMinutes": 5, "portal.keepHistory": true, "portal.gateNotices": true])
        history = historyStore.load(migrating: preferences)
        if let data = preferences.data(forKey: checkpoint) {
            trip = try? JSONDecoder().decode(Trip.self, from: data)
            restored = trip != nil
            trip?.suspend()
        }
        alerts = RouteAlerts(store: preferences, restoring: Self.activityID(for: trip))
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
        manager.delegate = self
        scheduleDisconnectIfNeeded()
        syncPermission()
    }
    var authorized: Bool { permission == .authorizedAlways || permission == .authorizedWhenInUse }
    var canMeasure: Bool { authorized && precise }

    func requestPermission() {
        if permission == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if authorized && !precise {
            manager.requestTemporaryFullAccuracyAuthorization(withPurposeKey: "Measure")
        }
    }

    // iOS shows the upgrade from While Using to Always once; later changes go through Settings.
    func requestAlways() { manager.requestAlwaysAuthorization() }

    private func syncPermission() {
        permission = manager.authorizationStatus
        precise = manager.accuracyAuthorization == .fullAccuracy
        awaitingCarPermission =
            preferences.bool(forKey: "portal.carConnected") && !preferences.bool(forKey: "portal.carStopped") && !canMeasure
        if !canMeasure { speeds = SpeedWindow(); gateFix = nil }
        if trip == nil && canMeasure && preferences.bool(forKey: "portal.carConnected") && !preferences.bool(forKey: "portal.carStopped") {
            start(.automatic, parked: true)
            preferences.set(true, forKey: "portal.carOwned")
        }
        if trip == nil {
            if calibrating && canMeasure { manager.startUpdatingLocation() } else { stopTracking() }
            return
        }
        #if DEBUG
            if isDemo { return }
        #endif
        if canMeasure { track() } else { stopTracking(); trip?.interrupt(); persist() }
        refreshRoute()
    }

    func calibrate(_ active: Bool) {
        calibrating = active
        syncPermission()
    }
    func carConnected() {
        finishExpiredConnection()
        disconnectTask?.cancel()
        preferences.removeObject(forKey: "portal.disconnectDeadline")
        preferences.set(true, forKey: "portal.carConnected")
        guard !preferences.bool(forKey: "portal.carStopped") else { return }
        if trip != nil && trip?.mode != .automatic {
            endRoute()
            trip?.mode = .automatic
            trip?.pace = nil
            trip?.automaticSessionID = UUID()
            gateFix = nil
            persist()
        }
        syncPermission()
    }
    func carDisconnected() {
        preferences.set(false, forKey: "portal.carConnected")
        preferences.set(false, forKey: "portal.carStopped")
        awaitingCarPermission = false
        guard preferences.bool(forKey: "portal.carOwned"), trip != nil else { return }
        if preferences.object(forKey: "portal.disconnectDeadline") == nil {
            preferences.set(Date.now.addingTimeInterval(30), forKey: "portal.disconnectDeadline")
        }
        scheduleDisconnectIfNeeded()
    }

    private func scheduleDisconnectIfNeeded() {
        disconnectTask?.cancel()
        guard let deadline = preferences.object(forKey: "portal.disconnectDeadline") as? Date else { return }
        if deadline <= .now { finishExpiredConnection(); return }
        disconnectTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(deadline.timeIntervalSinceNow))
                self?.finishExpiredConnection()
            } catch {}
        }
    }

    private func finishExpiredConnection() {
        guard let deadline = preferences.object(forKey: "portal.disconnectDeadline") as? Date,
            deadline <= .now
        else { return }
        preferences.removeObject(forKey: "portal.disconnectDeadline")
        if preferences.bool(forKey: "portal.carOwned"), !preferences.bool(forKey: "portal.carConnected") {
            finish(at: deadline)
        }
    }

    func endRoute() {
        if let meters = trip?.totalMeters { trip?.closeRoute(at: .now, meters: meters, partial: false) }
        refreshRoute()
        persist()
    }
    private func refreshRoute(alert: Bool = false) {
        #if DEBUG
            if isDemo { return }
        #endif
        let session = Self.activityID(for: trip)
        let now = Date.now
        let extra = trip?.estimatedMeters(at: now, speed: lastSpeed)
        // During a GPS gap the average continues at the last speed, marked as an estimate.
        func shown(_ measure: RouteMeasure, total: Double) -> RouteMeasure {
            guard let extra else { return measure }
            var copy = measure
            _ = copy.sample(totalMeters: total + extra, at: now)
            return copy
        }
        if let trip, let route = trip.route {
            alerts.sync(
                shown(route, total: trip.totalMeters), name: route.title ?? String(localized: "Tratta manuale"), session: session,
                inSection: route.sectionID != nil, alert: alert, estimated: extra != nil,
                meters: max(0, trip.totalMeters - route.initialMeters) + (extra ?? 0), progress: trip.sectionProgress(extra: extra ?? 0))
        } else if let trip, let pace = trip.pace {
            alerts.sync(
                shown(pace, total: trip.totalMeters), name: String(localized: "Manuale · dal Reset"), session: session, inSection: false,
                alert: alert, estimated: extra != nil, meters: max(0, trip.totalMeters - pace.initialMeters) + (extra ?? 0))
        } else if let trip, let id = trip.automaticSessionID {
            var general = RouteMeasure(start: trip.intervalStart, initialMeters: 0)
            general.id = id
            if let time = trip.lastFix, !trip.interrupted { _ = general.sample(totalMeters: trip.intervalMeters, at: time) }
            alerts.sync(
                shown(general, total: trip.intervalMeters), name: String(localized: "Automatica · GPS"), session: session, inSection: false,
                estimated: extra != nil, meters: trip.intervalMeters + (extra ?? 0), parked: trip.parked == true)
        } else {
            alerts.sync(nil, name: "", session: nil, inSection: false)
        }
    }
    /// Removes summaries from the history file.
    func deleteSummaries(_ ids: Set<TripSummary.ID>) {
        history.removeAll { ids.contains($0.id) }
        do { try historyStore.save(history) } catch { Logger().error("History: \(error.localizedDescription)") }
    }
    /// The same id for the whole measurement, derived from its start so a relaunch finds its activity again.
    static func activityID(for trip: Trip?) -> UUID? {
        guard let trip else { return nil }
        let millis = UInt64(max(0, trip.start.timeIntervalSinceReferenceDate * 1000))
        return UUID(uuidString: String(format: "00000000-0000-4000-8000-%012llx", millis))
    }
    private func track() {
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        if backgroundSession == nil { backgroundSession = CLBackgroundActivitySession() }
        manager.startUpdatingLocation()
        // If iOS terminates Portal mid-drive, a significant move relaunches it in the background: init restores the
        // checkpoint, `syncPermission` calls `track()` again and the same Live Activity resumes. Needs «Sempre».
        manager.startMonitoringSignificantLocationChanges()
        if estimateTask == nil {
            estimateTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(5))
                    guard let self, let trip = self.trip else { continue }
                    if trip.estimatedMeters(at: .now, speed: self.lastSpeed) != nil { self.refreshRoute() }
                }
            }
        }
    }
    private func stopTracking() {
        manager.stopUpdatingLocation()
        manager.stopMonitoringSignificantLocationChanges()
        backgroundSession?.invalidate()
        backgroundSession = nil
        estimateTask?.cancel()
        estimateTask = nil
    }
    func start(_ mode: MeasurementMode, parked: Bool = false) {
        guard canMeasure, trip == nil else { return }
        restored = false
        trip = Trip(start: .now)
        trip?.mode = mode
        if parked { trip?.parked = true }
        gateFix = nil
        if mode == .automatic { trip?.automaticSessionID = UUID() } else { trip?.pace = RouteMeasure(start: .now, initialMeters: 0) }
        refreshRoute()
        persist()
        track()
    }

    /// Marks the gantry being passed: the first mark is the entry, the second saves the section driven since.
    @discardableResult func markGate() -> String {
        guard trip != nil, let fix = lastLocation, Date.now.timeIntervalSince(fix.timestamp) <= 3,
            (0...18).contains(fix.horizontalAccuracy), fix.course >= 0, fix.speed > 5
        else {
            return String(localized: "Qui il GPS non prende abbastanza. Riprova quando passi sotto il portale.")
        }
        guard let entry = markedEntry else {
            markedEntry = Reading(fix)
            markTrack = [Reading(fix)]
            entryCourse = fix.course
            return String(localized: "Ingresso segnato. Ora manca l’uscita: segna anche quella, quando ci passi sotto.")
        }
        markTrack.append(Reading(fix))
        defer { markedEntry = nil; markTrack = [] }
        guard let section = RouteCatalog.Section.learned(track: markTrack, entryCourse: entryCourse, exitCourse: fix.course, at: entry.time)
        else {
            return String(localized: "Un po’ troppo corta per essere una tratta. Segna di nuovo l’ingresso.")
        }
        do { try catalog.learn(section) } catch {
            return String(localized: "Non siamo riusciti a salvare la tratta. Riprova al prossimo passaggio.")
        }
        return String(localized: "Tratta salvata. Dalla prossima volta la riconosciamo da soli.")
    }

    func reset() {
        #if DEBUG
            updateDemo(at: .now)
        #endif
        guard trip?.reset(at: .now, event: UUID()) == true else { return }
        resetCount += 1
        persist()
        AccessibilityNotification.Announcement(String(localized: "Media azzerata")).post()
    }

    func finish(at end: Date = .now) {
        #if DEBUG
            updateDemo(at: .now)
        #endif
        guard var trip else { return }
        disconnectTask?.cancel()
        preferences.removeObject(forKey: "portal.disconnectDeadline")
        trip.closeRoute(at: end, meters: trip.totalMeters, partial: true)
        let summary = TripSummary(trip: trip, ended: end)
        // Connected and disconnected without driving: nothing to show or keep.
        lastSummary = trip.parked == true ? nil : summary
        var save = preferences.bool(forKey: "portal.keepHistory") && trip.parked != true
        #if DEBUG
            if isDemo { save = false }
        #endif
        if save {
            history.removeAll { $0.id == summary.id }
            history.insert(summary, at: 0)
            do { try historyStore.save(history) } catch { Logger().error("History: \(error.localizedDescription)") }
        }
        if preferences.bool(forKey: "portal.carConnected") { preferences.set(true, forKey: "portal.carStopped") }
        preferences.set(false, forKey: "portal.carOwned")
        gateFix = nil
        markedEntry = nil
        markTrack = []
        stopTracking()
        manager.allowsBackgroundLocationUpdates = false
        self.trip = nil
        speeds = SpeedWindow()
        refreshRoute()
        #if DEBUG
            isDemo = false
            demoEntry = nil
        #endif
        restored = false
        persist()
    }

    private func persist() {
        #if DEBUG
            if isDemo { return }
        #endif
        if let trip, let data = try? JSONEncoder().encode(trip) {
            preferences.set(data, forKey: checkpoint)
        } else if trip == nil {
            preferences.removeObject(forKey: checkpoint)
        }
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { syncPermission() }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        finishExpiredConnection()
        guard canMeasure else { return }
        #if DEBUG
            if isDemo { return }
        #endif
        let now = Date.now
        var crossing: Date?
        let catalogNow = catalog.active
        for fix in locations {
            speeds.ingest(fix, now: now)
            lastLocation = fix
            if fix.speed >= 0 { current = (fix.speed * 3.6, fix.timestamp) }
            if markedEntry != nil, (0...18).contains(fix.horizontalAccuracy), fix.timestamp > (markTrack.last?.time ?? .distantPast) {
                markTrack.append(Reading(fix))
            }
            if trip?.parked == true {
                guard (speeds.average(at: fix.timestamp) ?? 0) > 10 else { continue }
                trip?.depart(at: fix.timestamp)
            }
            let previous = trip?.lastFix
            let meters = trip?.totalMeters ?? 0
            let point = Reading(fix)
            trip?.ingest(point, now: now)
            if trip?.interrupted == true { gateFix = nil }
            if let current = trip, current.lastFix != previous, current.lastFix == fix.timestamp {
                let before = trip?.route
                if let gateFix {
                    trip?.detect(in: catalogNow, from: gateFix, to: point, previousMeters: meters)
                    // A clean exit confirms an unverified section for good.
                    if let id = before?.sectionID, trip?.route?.id != before?.id, trip?.completedRoutes?.last?.partial == false {
                        try? catalog.confirm(id)
                    }
                }
                if trip?.mode == .automatic,
                    let event = gateWatch.gateEvent(
                        before: before, after: trip?.route, fix: point, course: fix.course, speed: fix.speed, routes: catalogNow.routes)
                {
                    alerts.announce(GateWatch.banner(for: event, before: before, now: trip?.route, closed: trip?.completedRoutes?.last))
                }
                gateFix = point
                if trip?.mode == .automatic, fix.speed > 3, (0...3).contains(now.timeIntervalSince(fix.timestamp)),
                    let notice = gateWatch.check(point, course: fix.course, routes: catalogNow.routes, active: trip?.route?.section)
                {
                    alerts.notice(notice.title, notice.body)
                }
                let minutes = preferences.integer(forKey: "portal.alertMinutes")
                if trip?.route != nil {
                    if trip?.route?.sample(totalMeters: current.totalMeters, at: fix.timestamp, alertMinutes: minutes) == true {
                        crossing = trip?.route?.aboveSince
                    }
                } else if trip?.pace?.sample(totalMeters: current.totalMeters, at: fix.timestamp, alertMinutes: minutes) == true {
                    crossing = trip?.pace?.aboveSince
                }
            }
        }
        let recent = trip?.lastFix.map { (0...15).contains(now.timeIntervalSince($0)) } ?? false
        refreshRoute(alert: recent && crossing != nil && crossing == (trip?.route ?? trip?.pace)?.aboveSince)
        if trip?.interrupted == false && trip?.lastFix != nil { restored = false }
        persist()
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        speeds = SpeedWindow()
        gateFix = nil
        guard trip != nil else { return }
        trip?.interrupt()
        refreshRoute()
        persist()
    }

    #if DEBUG
        // Isolated fixture for the design review. No location access or checkpoint writes.
        func startDemo() {
            guard trip == nil else { return }
            let now = Date.now
            let start = now.addingTimeInterval(-539)
            var sample = Trip(start: start)
            for t in 0...539 {
                let fix = CLLocation(
                    coordinate: .init(latitude: Self.demoLatitude(Double(t)), longitude: 11),
                    altitude: 0, horizontalAccuracy: 4, verticalAccuracy: 4,
                    timestamp: start.addingTimeInterval(Double(t)))
                sample.ingest(Reading(fix), now: now)
            }
            isDemo = true
            demoEntry = start
            // A 34 km section, so the ring shows an entry already behind and an exit still ahead.
            sample.route = RouteMeasure(
                start: start, initialMeters: 0, title: "Tutor · A1 verso Bologna · Demo",
                section: .init(
                    id: "demo", name: "Demo", entry: .init(latitude: 44, longitude: 11, bearing: 0),
                    exit: .init(latitude: 44.305, longitude: 11, bearing: 0), centerline: [[11, 44], [11, 44.305]]))
            current = (0.0002105 * 111_132 * 3.6, now)
            let demoMeters = sample.totalMeters
            _ = sample.route?.sample(totalMeters: demoMeters, at: now)
            trip = sample
        }
        // 140 km/h up to the moment the demo opens, then 84 km/h, so the average from Reset and the section average diverge.
        private static func demoLatitude(_ elapsed: Double) -> Double {
            44 + min(elapsed, 539) * 0.00035 + max(0, elapsed - 539) * 0.0002105
        }
        func updateDemo(at date: Date) {
            guard isDemo, let start = demoEntry else { return }
            let elapsed = date.timeIntervalSince(start)
            let fix = CLLocation(
                coordinate: .init(latitude: Self.demoLatitude(elapsed), longitude: 11),
                altitude: 0, horizontalAccuracy: 4, verticalAccuracy: 4, timestamp: date)
            trip?.ingest(Reading(fix), now: date)
            current = (0.0002105 * 111_132 * 3.6, date)
            if let meters = trip?.totalMeters { _ = trip?.route?.sample(totalMeters: meters, at: date) }
        }
    #endif
}
