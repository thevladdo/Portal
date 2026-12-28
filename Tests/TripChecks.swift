// Run with Tests/run-checks.sh; add --live to rebuild from the public sources, --live --write-bundle to refresh Portal/Resources/RouteCatalog.json.
import CoreLocation
import Foundation

@main
struct TripChecks {
    @MainActor static func main() async throws {
        if CommandLine.arguments.contains("--live") {
            try await CatalogChecks.live(writeBundle: CommandLine.arguments.contains("--write-bundle"))
        }
        for (hour, expected) in [
            (0, "Buonasera"), (3, "Buonasera"), (4, "Buongiorno"), (12, "Buongiorno"),
            (13, "Buon pomeriggio"), (15, "Buon pomeriggio"), (16, "Buonasera"), (23, "Buonasera"),
        ] {
            precondition(portalGreeting(hour: hour) == expected)
        }
        let start = Date(timeIntervalSinceReferenceDate: 10000)
        func date(_ t: Double) -> Date { start.addingTimeInterval(t) }
        func point(_ t: Double, _ latitude: Double, accuracy: Double = 4) -> Reading {
            Reading(
                CLLocation(
                    coordinate: .init(latitude: latitude, longitude: 11), altitude: 0,
                    horizontalAccuracy: accuracy, verticalAccuracy: 5, timestamp: date(t)))
        }
        var trip = Trip(start: start)
        precondition(trip.interval(at: date(1)).average == nil)
        for t in 0...10 { trip.ingest(point(Double(t), 44 + Double(t) * 0.0001), now: date(Double(t))) }
        let distance = trip.totalMeters
        precondition((109...113).contains(distance))
        for t in 11...20 { trip.ingest(point(Double(t), 44.001), now: date(Double(t))) }
        precondition(abs((trip.interval(at: date(20)).average ?? 0) - distance * 3.6 / 20) < 0.001)
        trip.ingest(point(19, 42), now: date(21))
        trip.ingest(point(21, 41), now: date(21))
        precondition(trip.totalMeters == distance && trip.interrupted)
        trip.ingest(point(22, 44.001), now: date(22))
        let event = UUID()
        precondition(trip.reset(at: date(23), event: event))
        precondition(!trip.reset(at: date(24), event: event))
        precondition(!trip.reset(at: date(23.1), event: UUID()))
        precondition(trip.intervalMeters == 0 && trip.intervalStart == date(23) && trip.intervals.count == 1)
        precondition(trip.interval(at: date(23)).average == 0)
        trip.ingest(point(22.5, 43), now: date(24))
        trip.ingest(point(24, 44.001), now: date(24))
        trip.ingest(point(25, 44.0015, accuracy: 200), now: date(25))
        precondition(trip.interrupted)
        trip.ingest(point(80, 46), now: date(80))
        precondition(trip.totalMeters == distance && trip.partial)
        let restored = try JSONDecoder().decode(Trip.self, from: JSONEncoder().encode(trip))
        precondition(restored.totalMeters == trip.totalMeters && restored.intervalStart == date(23))
        precondition(trip.reset(at: date(81), event: UUID()))
        precondition(!trip.reset(at: date(82), event: event))
        var route = RouteMeasure(start: start, initialMeters: 100)
        var alerts: [Int] = []
        for t in 1...400 {
            if route.sample(totalMeters: 100 + Double(t) * 40, at: date(Double(t))) { alerts.append(t) }
        }
        precondition(alerts == [301])
        let sameID = try JSONDecoder().decode(RouteMeasure.self, from: JSONEncoder().encode(route))
        precondition(sameID.id == route.id && sameID.notified)
        route.interrupt()
        precondition(route.average == nil && !route.notified && route.aboveSince == nil)
        for t in 401...701 {
            if route.sample(totalMeters: 100 + Double(t) * 40, at: date(Double(t))) { alerts.append(t) }
        }
        precondition(alerts == [301, 701])
        _ = route.sample(totalMeters: 100 + 702 * 120 / 3.6, at: date(702))
        precondition(route.aboveSince == nil)
        var manual = Trip(start: start)
        manual.route = RouteMeasure(start: start, initialMeters: 0)
        _ = manual.route?.sample(totalMeters: 40, at: date(1))
        precondition(manual.reset(at: date(2), event: UUID()))
        precondition(manual.route?.aboveSince == date(1))
        _ = manual.route?.sample(totalMeters: 1600, at: date(40))
        precondition(manual.route?.aboveSince == date(40))

        var custom = RouteMeasure(start: start, initialMeters: 0)
        var notifications = 0
        for t in 1...100 {
            if custom.sample(totalMeters: Double(t) * 40, at: date(Double(t)), alertMinutes: 1) {
                precondition(t == 61)
                notifications += 1
            }
        }
        precondition(notifications == 1)
        let catalog = try RouteCatalog.decode(Data(contentsOf: URL(fileURLWithPath: "Portal/Resources/RouteCatalog.json")))
        precondition(catalog.routes.count > 100)
        for section in catalog.routes {
            let gate = section.entry
            func nearGate(_ meters: Double, _ side: Double, _ t: Double) -> Reading {
                let bearing = gate.bearing * .pi / 180
                let latitude = gate.latitude + (meters * cos(bearing) - side * sin(bearing)) / 111320
                let longitude = gate.longitude + (meters * sin(bearing) + side * cos(bearing)) / (111320 * cos(gate.latitude * .pi / 180))
                return Reading(
                    CLLocation(
                        coordinate: .init(latitude: latitude, longitude: longitude), altitude: 0,
                        horizontalAccuracy: 4, verticalAccuracy: 4, timestamp: date(t)))
            }
            let a = nearGate(-15, 0, 0), b = nearGate(15, 0, 1)
            precondition(gate.crossing(a, b) != nil)
            precondition(gate.crossing(nearGate(15, 0, 0), nearGate(-15, 0, 1)) == nil)
            precondition(gate.crossing(nearGate(-15, 25, 0), nearGate(15, 25, 1)) == nil)
            var auto = Trip(start: start)
            auto.mode = .automatic
            auto.ingest(a, now: date(0))
            auto.ingest(b, now: date(1))
            auto.detect(in: catalog, from: a, to: b, previousMeters: 0)
            precondition(auto.route?.sectionID == section.id)
            precondition(section.isOnRoute(b))
            let routeMeters = auto.totalMeters
            _ = auto.route?.sample(totalMeters: routeMeters, at: b.time)
            let off = nearGate(0, 400, 40), farther = nearGate(0, 415, 41)
            auto.ingest(off, now: off.time)
            auto.ingest(farther, now: farther.time)
            auto.detect(in: catalog, from: off, to: farther, previousMeters: 30)
            precondition(auto.route == nil && auto.completedRoutes?.last?.partial == true)
        }
        var vehicle = Vehicle()
        vehicle.tire = "205/55 R16"
        precondition(abs((vehicle.diameterMM ?? 0) - 631.9) < 0.001)
        for gps in [50, 60, 70, 80, 90, 100, 105, 110, 115, 120] {
            precondition(vehicle.add(gps: Double(gps), dashboard: Double(gps) * 1.05))
        }
        precondition(abs((vehicle.dashboard(atGPS: 100) ?? 0) - 105) < 1e-6)
        func dashboard(_ vehicle: Vehicle, _ gps: Double) -> Double { vehicle.dashboard(atGPS: gps)! }
        var line = Vehicle()
        precondition(line.dashboard(atGPS: 70) == nil)
        precondition(line.add(gps: 50, dashboard: 51))
        precondition(abs(dashboard(line, 100) - 102) < 1e-9, "one point is a percentage")
        var two = Vehicle()
        precondition(two.add(gps: 50, dashboard: 54) && two.add(gps: 100, dashboard: 107))
        precondition(abs(two.calibration!.slope - 1.06) < 1e-9 && abs(two.calibration!.offset - 1) < 1e-9)
        precondition(abs(dashboard(two, 65) - 69.9) < 1e-9 && abs(dashboard(two, 180) - 191.8) < 1e-9)
        var clean = Vehicle()
        for gps in [50.0, 70, 90, 110, 130, 140] { precondition(clean.add(gps: gps, dashboard: 1.04 * gps + 2)) }
        precondition(abs(clean.calibration!.slope - 1.04) < 1e-9 && abs(clean.calibration!.offset - 2) < 1e-9)
        precondition(abs(dashboard(clean, 10) - 12.4) < 1e-9 && abs(dashboard(clean, 180) - 189.2) < 1e-9)
        // Readings rounded to whole km/h, as typed from the dashboard, still predict 10 and 180 within 0,5 km/h.
        var typed = Vehicle()
        for gps in [50.0, 70, 90, 110, 130, 140] { precondition(typed.add(gps: gps, dashboard: (1.04 * gps + 2).rounded())) }
        precondition(abs(dashboard(typed, 10) - 12.4) < 0.5 && abs(dashboard(typed, 180) - 189.2) < 0.5)
        // A fit that would under-read at low speed is held to a percentage through zero.
        var steep = Vehicle()
        precondition(steep.add(gps: 50, dashboard: 51) && steep.add(gps: 80, dashboard: 84))
        precondition(steep.calibration!.offset == 0 && abs(steep.calibration!.slope - 9270.0 / 8900) < 1e-12)
        precondition(dashboard(steep, 0.4) == 0)
        clean.points.removeAll { $0.gps == 140 }
        precondition(clean.points.count == 5 && abs(dashboard(clean, 180) - 189.2) < 1e-9, "removing one point keeps the others")
        // Whole km/h around 1.06 × GPS + 1.5: the line must reproduce readings taken between them within 1 km/h.
        var measured = Vehicle()
        for (gps, dash) in [(45.0, 49.0), (80.0, 86.0), (105.0, 113.0), (118.0, 127.0), (134.0, 144.0)] {
            precondition(measured.add(gps: gps, dashboard: dash))
        }
        for (gps, read) in [(70.0, 76.0), (60.0, 65.0), (35.0, 39.0), (28.0, 31.0)] {
            precondition(abs(measured.displayed(gps) - read) < 1, "GPS \(gps) → \(measured.displayed(gps)) vs \(read)")
        }
        precondition(measured.displayed(0.4) == 0.4 && measured.displayed(118) > 126)
        measured.showEstimate = false
        precondition(measured.displayed(118) == 118 && measured.displayLine == nil, "switched off: real GPS values")
        measured.showEstimate = true
        // Points at similar speeds with whole km/h: the free line would add 46 km/h standing still.
        var narrow = Vehicle()
        precondition(narrow.add(gps: 100, dashboard: 106) && narrow.add(gps: 105, dashboard: 109))
        precondition(narrow.calibration!.offset == 4 && (134...136).contains(dashboard(narrow, 130)))
        // Points saved before tyres were tied to them still load.
        let old = try! JSONDecoder().decode(CalibrationPoint.self, from: Data(#"{"id":"\#(UUID())","gps":100,"dashboard":107}"#.utf8))
        precondition(old.tire == nil)
        // New tyres, over 1 % taller: the wheel turns less, so the percentage shrinks by that much and the margin stays.
        var before = Vehicle()
        before.tire = "205/55 R16"
        for gps in [50.0, 90, 130] { precondition(before.add(gps: gps, dashboard: 1.05 * gps + 2)) }
        before.points[0].tire = nil
        var after = before
        after.tire = "215/55 R16"
        let ratio = before.diameterMM! / after.diameterMM!
        after.settlePoints(from: before, corrected: false)
        precondition(ratio < 0.99 && after.points.allSatisfy { $0.tire == before.diameterMM })
        precondition(abs(after.calibration!.slope - 1.05 * ratio) < 1e-9 && abs(after.calibration!.offset - 2) < 1e-9)
        precondition(after.add(gps: 110, dashboard: 1.05 * ratio * 110 + 2) && abs(after.calibration!.offset - 2) < 1e-9, "old and new mix")
        // Back to the first tyres: the first line returns. A mistyped size changes nothing.
        var back = after
        back.points.removeLast(); back.tire = before.tire
        back.settlePoints(from: after, corrected: false)
        precondition(abs(back.calibration!.slope - 1.05) < 1e-9)
        var fixed = before
        fixed.tire = "215/55 R16"
        fixed.settlePoints(from: before, corrected: true)
        precondition(fixed.fitted.map(\.gps) == fixed.points.map(\.gps) && abs(fixed.calibration!.slope - 1.05) < 1e-9)
        // No size: the points count as they are. A size entered later belongs to them.
        var late = Vehicle()
        precondition(late.add(gps: 100, dashboard: 105) && late.points[0].tire == nil)
        let unsized = late
        late.tire = "205/55 R16"
        late.settlePoints(from: unsized, corrected: false)
        precondition(late.points[0].tire == late.diameterMM && abs(dashboard(late, 100) - 105) < 1e-9)
        precondition(Vehicle.plausible(gps: 120, dashboard: 128) && Vehicle.plausible(gps: 30, dashboard: 34))
        precondition(!Vehicle.plausible(gps: 120, dashboard: 12) && !Vehicle.plausible(gps: 100, dashboard: 120))
        print("OK · pneumatici e calibrazione: cambio, ritorno, misura corretta, punti vecchi, margine tra 0 e 4 km/h, letture strane")
        print("OK · calibrazione a punti: retta su tutti i punti, margine non negativo, 10 e 180 km/h, rimozione singola")
        // Manual mode: Reset restarts the stretch that drives the 130 alert; automatic mode keeps its sections.
        var paced = Trip(start: start)
        paced.mode = .manual
        for t in 0...10 { paced.ingest(point(Double(t), 44 + Double(t) * 0.0004), now: date(Double(t))) }
        precondition(paced.reset(at: date(10), event: UUID()))
        precondition(paced.pace?.start == date(10) && paced.pace?.initialMeters == paced.totalMeters)
        var automatic = Trip(start: start)
        automatic.mode = .automatic
        precondition(automatic.reset(at: date(1), event: UUID()) && automatic.pace == nil)
        // A 40 s tunnel at 108 km/h: the stretch is credited, the trip stays whole, the average stays true.
        var tunnel = Trip(start: start)
        for t in 0...10 { tunnel.ingest(point(Double(t), 44 + Double(t) * 0.00027), now: date(Double(t))) }
        let beforeTunnel = tunnel.totalMeters
        for t in 50...60 { tunnel.ingest(point(Double(t), 44 + Double(t) * 0.00027), now: date(Double(t))) }
        let straight = point(0, 44).location.distance(from: point(60, 44 + 60 * 0.00027).location)
        precondition(abs(tunnel.totalMeters - straight) < 5 && tunnel.totalMeters > beforeTunnel + 1_000 && !tunnel.partial)
        // During the tunnel the estimate runs at the last speed, from 3 s up to 10 min without fixes.
        precondition(tunnel.estimatedMeters(at: date(70), speed: 30) == 300 && tunnel.estimatedMeters(at: date(62), speed: 30) == nil)
        precondition(tunnel.estimatedMeters(at: date(700), speed: 30) == nil && tunnel.estimatedMeters(at: date(70), speed: 1) == nil)
        precondition(abs((tunnel.interval(at: date(60)).average ?? 0) - straight * 3.6 / 60) < 0.5)
        print("OK · Reset manuale come tratta: l’avviso segue la media dal Reset")
        let utc = portalCalendar(timeZone: TimeZone(identifier: "UTC")!, locale: Locale(identifier: "it_IT"))
        func day(_ text: String) -> Date { ISO8601DateFormatter().date(from: text + "T10:00:00Z")! }
        let friday = day("2026-12-04")
        let titles = ["2026-12-04", "2026-12-03", "2026-12-02", "2026-12-01", "2026-11-30", "2026-11-29", "2025-12-04"]
            .map { historyDayTitle(day($0), now: friday, calendar: utc) }
        precondition(
            titles == ["Oggi", "Ieri", "Mercoledì", "Martedì", "Lunedì", "Domenica 29 novembre", "Giovedì 4 dicembre 2025"],
            "\(titles)")
        // On a Monday last weekend already belongs to the previous week: dates.
        let monday = day("2026-12-07")
        precondition(historyDayTitle(day("2026-12-05"), now: monday, calendar: utc) == "Sabato 5 dicembre")
        precondition(historyDayTitle(day("2026-12-04"), now: monday, calendar: utc) == "Venerdì 4 dicembre")
        print("OK · storico: oggi, ieri, giorni della settimana, date")
        // History file: one-time migration from the preferences, rereading, a damaged file set aside.
        let folder = FileManager.default.temporaryDirectory.appending(path: "portal-history-\(UUID().uuidString)")
        let suite = "portal.checks.\(UUID().uuidString)"
        let prefs = UserDefaults(suiteName: suite)!
        var driven = Trip(start: start)
        for t in 0...10 { driven.ingest(point(Double(t), 44 + Double(t) * 0.0003), now: date(Double(t))) }
        let summary = TripSummary(trip: driven, ended: date(10))
        prefs.set(try JSONEncoder().encode([summary]), forKey: "portal.history")
        let historyStore = HistoryStore(directory: folder)
        precondition(historyStore.load(migrating: prefs).count == 1 && prefs.data(forKey: "portal.history") == nil)
        precondition(historyStore.load(migrating: prefs).first?.total.meters == summary.total.meters, "read back from the file")
        try historyStore.save([summary, summary])
        precondition(historyStore.load(migrating: prefs).count == 2)
        try Data("[{\"total\":".utf8).write(to: historyStore.file)
        precondition(historyStore.load(migrating: prefs).isEmpty)
        let kept = try FileManager.default.contentsOfDirectory(atPath: folder.path()).filter { $0.contains("damaged") }
        precondition(kept.count == 1, "the unreadable file is kept aside")
        try? FileManager.default.removeItem(at: folder)
        prefs.removePersistentDomain(forName: suite)
        print("OK · storico su file: migrazione, scrittura atomica, file corrotto")
        precondition(vehicle.points.count == Vehicle.maxPoints && !vehicle.add(gps: 125, dashboard: 130))
        var window = SpeedWindow()
        func speed(_ t: Int, _ kmh: Double, accuracy: Double = 0.15) -> CLLocation {
            CLLocation(
                coordinate: .init(latitude: 44, longitude: 11), altitude: 0,
                horizontalAccuracy: 5, verticalAccuracy: 5, course: 0, courseAccuracy: 1,
                speed: kmh / 3.6, speedAccuracy: accuracy, timestamp: date(Double(t)))
        }
        window.ingest(speed(1, 101.1), now: date(1))
        precondition(abs((window.average(at: date(1)) ?? 0) - 101.1) < 1e-9, "a single fix is enough to capture")
        // Jitter on the decimals, as with cruise control on: the 5 s mean, not a stability wait.
        for (t, kmh) in [(2, 100.6), (3, 101.8), (4, 101.4), (5, 100.9), (6, 101.2), (7, 101.5)] {
            window.ingest(speed(t, kmh), now: date(Double(t)))
        }
        precondition(abs((window.average(at: date(7)) ?? 0) - (100.6 + 101.8 + 101.4 + 100.9 + 101.2 + 101.5) / 6) < 1e-9)
        precondition(window.average(at: date(6.6)) != nil, "a tick just before the newest fix still reads the speed")
        precondition(window.average(at: date(13)) == nil, "older than 5 s")
        window.ingest(speed(8, 100, accuracy: 3), now: date(8))
        precondition(window.average(at: date(8)) != nil, "one rough fix doesn't throw away the good ones")
        window.ingest(speed(9, 0), now: date(9))
        precondition(window.average(at: date(9)) == nil, "stopped")
        // 65 km/h on cruise control while iOS gives a rough speed, or none, for the whole drive.
        for accuracy in [3.0, -1.0] {
            var rough = SpeedWindow()
            for t in 0...60 {
                let drift = Double(t % 3) * 0.000004
                let fix = CLLocation(
                    coordinate: .init(latitude: 44 + Double(t) * 65 / 3.6 / 111_111 + drift, longitude: 11), altitude: 0,
                    horizontalAccuracy: 8, verticalAccuracy: 5, course: 0, courseAccuracy: 1,
                    speed: accuracy < 0 ? -1 : 25, speedAccuracy: accuracy, timestamp: date(Double(t)))
                rough.ingest(fix, now: date(Double(t) + 4))
                if t > 5 { precondition(abs((rough.average(at: date(Double(t))) ?? 0) - 65) < 1, "same drive as the average") }
            }
        }
        var still = SpeedWindow()
        for t in 0...60 {
            still.ingest(
                CLLocation(
                    coordinate: .init(latitude: 44 + Double(t % 4) * 0.00001, longitude: 11), altitude: 0, horizontalAccuracy: 8,
                    verticalAccuracy: 5, course: -1, courseAccuracy: -1, speed: -1, speedAccuracy: -1, timestamp: date(Double(t))),
                now: date(Double(t)))
            precondition(still.average(at: date(Double(t))) == nil, "GPS noise in a parked car is not a speed")
        }
        // CarPlay connects five minutes before leaving: the average must not count them.
        var car = Trip(start: start)
        car.parked = true
        precondition(!car.reset(at: date(60), event: UUID()), "nothing to reset yet")
        car = try JSONDecoder().decode(Trip.self, from: JSONEncoder().encode(car))
        precondition(car.parked == true, "a relaunch keeps waiting")
        car.depart(at: date(300))
        for t in 300...360 { car.ingest(point(Double(t), 44 + Double(t - 300) * 0.0002), now: date(Double(t))) }
        let drive = TripSummary(trip: car, ended: date(360)).total
        precondition(drive.start == date(300) && abs((drive.average ?? 0) - 80) < 1 && car.start == start)
        // Unknown accuracy (-1, as the Simulator and some device fixes report) is usable.
        var unknown = SpeedWindow()
        for t in 10...13 { unknown.ingest(speed(t, 50, accuracy: -1), now: date(Double(t))) }
        precondition(abs((unknown.average(at: date(13)) ?? 0) - 50) < 1e-9)
        print(
            "OK · soglia, cinque minuti, interruzione, riarmo, Reset, persistenza, pneumatici, dieci punti media GPS di 5 s e partenza sopra i 10 km/h"
        )
        print("OK · saluti, distanza, sosta, campioni anomali, Reset, perdita GPS e ripristino")
        try await CatalogChecks.run()
    }
}
