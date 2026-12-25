import CoreLocation
import Foundation

/// Catalog sync scenarios: offline first launch, interrupted downloads, and an update while driving a section.
@MainActor
enum CatalogChecks {
    // Straight northbound sections at longitude 11; each tuple is (id, from latitude, to latitude).
    static func geometry(_ lines: [(String, Double, Double)], unverified: Set<String> = []) -> Data {
        let features: [[String: Any]] = lines.map { id, from, to in
            let points = stride(from: from, through: to + 1e-9, by: 0.005).map { [11.0, $0] }
            return [
                "type": "Feature", "id": id,
                "properties": [
                    "start": "Nord \(id) Dir. Nord", "end": "Fine \(id)", "system": "Tutor 3.0",
                    "highway": "A99", "verified": unverified.contains(id) ? "no" : "yes",
                ],
                "geometry": ["type": "LineString", "coordinates": points],
            ]
        }
        return try! JSONSerialization.data(withJSONObject: ["type": "FeatureCollection", "features": features])
    }
    nonisolated static let census = try! JSONSerialization.data(withJSONObject: [
        "recordsTotal": 4,
        "data": [
            ["modello_dispositivo": "Tutor 3.0"], ["modello_dispositivo": "SICVe"],
            ["modello_dispositivo": "VERGILIUS PLUS"], ["tipo_dispositivo": "Velocità media", "modello_dispositivo": "T-EXSPEED"],
        ],
    ])

    nonisolated static func response(_ data: Data, declared: Int? = nil, status: Int = 200, gzip: Bool = false) -> (Data, URLResponse) {
        var headers = declared.map { ["Content-Length": String($0)] } ?? [:]
        // As URLSession hands it over: body already decoded, headers still describing the compressed transfer.
        if gzip { headers = ["Content-Length": String(data.count / 10), "Content-Encoding": "gzip"] }
        return (data, HTTPURLResponse(url: RouteCatalog.geometryURL, statusCode: status, httpVersion: nil, headerFields: headers)!)
    }
    static func store(
        _ directory: URL, bundled: RouteCatalog, geometry: Data?, census: Data? = census,
        declared: Int? = nil, status: Int = 200, gzip: Bool = false
    ) -> CatalogStore {
        CatalogStore(directory: directory, bundled: bundled) { url in
            let body = url == RouteCatalog.geometryURL ? geometry : census
            guard let body else { throw URLError(.notConnectedToInternet) }
            return response(body, declared: url == RouteCatalog.geometryURL ? declared : nil, status: status, gzip: gzip)
        }
    }

    static func run() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "portal-catalog-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "RouteCatalog.json")
        let fourLines = [("S", 44.0, 44.1), ("U", 45.0, 45.05), ("V", 45.1, 45.15), ("W", 45.2, 45.25)]
        let v1 = try RouteCatalog.build(
            geometry: geometry(fourLines), census: census, previous: nil, at: Date(timeIntervalSince1970: 1_000))
        precondition(v1.routes.count == 4 && v1.census == ["Tutor": 1, "SICVe": 1, "Vergilius": 1, "Altri": 1])
        precondition(v1.routes[0].name == "A99 · Nord S → Fine S" && abs(v1.routes[0].entry.bearing) < 0.1)
        precondition(v1.routes[0].centerline.count == 2, "a straight line simplifies to its two gates")

        // Sections from OpenStreetMap relations carry their own name and system, and stay to be confirmed.
        let relation = try JSONSerialization.data(withJSONObject: [
            "type": "FeatureCollection",
            "features": [
                [
                    "type": "Feature", "id": "osm1",
                    "properties": ["highway": "SP19", "name": "SP19 · limite 90", "system": "velocità media", "verified": "no"],
                    "geometry": ["type": "LineString", "coordinates": [[11.0, 46.0], [11.0, 46.03]]],
                ] as [String: Any]
            ],
        ])
        let other = try RouteCatalog.build(geometry: relation, census: census, previous: nil, at: .now).routes[0]
        precondition(other.id == "SP19-osm1" && other.name == "SP19 · limite 90" && other.system == "Altri" && other.verified == false)
        let notice = try RouteCatalog.decode(v1.encoded()).attribution
        precondition(notice?.contains("OpenStreetMap") == true, "the saved catalogue keeps the ODbL notice")
        print("OK · tratte da OpenStreetMap: nome e sistema propri, da confermare, attribuzione nel file")

        // First launch offline: the bundled copy is usable at once and nothing is written.
        let offline = store(directory, bundled: v1, geometry: nil)
        await offline.refresh()
        precondition(offline.current.version == v1.version && offline.failure?.hasPrefix("Sei offline") == true)
        precondition(!FileManager.default.fileExists(atPath: file.path()))

        // A valid download replaces the copy atomically and survives a relaunch.
        let online = store(directory, bundled: v1, geometry: geometry(fourLines))
        await online.refresh()
        precondition(online.failure == nil && online.current.updated > v1.updated && online.current.version == v1.version)
        // Both servers may answer gzip-compressed: the decoded body is longer than the declared length and still valid.
        let compressed = store(directory, bundled: v1, geometry: geometry(fourLines), gzip: true)
        await compressed.refresh()
        precondition(compressed.failure == nil, compressed.failure ?? "")
        let saved = try Data(contentsOf: file)
        precondition(store(directory, bundled: v1, geometry: nil).current.updated == online.current.updated)

        // Launch checks at most once a day; the manual button always checks.
        let fresh = store(directory, bundled: v1, geometry: nil)
        await fresh.refreshIfStale(now: fresh.current.updated.addingTimeInterval(3_600))
        precondition(fresh.lastCheck == nil && fresh.failure == nil, "checked less than a day ago: no download")
        await fresh.refreshIfStale(now: fresh.current.updated.addingTimeInterval(90_000))
        precondition(fresh.lastCheck != nil && fresh.failure?.hasPrefix("Sei offline") == true, "older than a day: download")
        print("OK · catalogo giornaliero: un controllo al giorno all’avvio, sempre a mano")

        // Interrupted or incomplete downloads keep the previous file and live copy.
        let full = geometry(fourLines)
        let broken: [(CatalogStore, String)] = [
            (
                store(directory, bundled: v1, geometry: full.prefix(full.count / 2), declared: full.count),
                "geometrie Tutor: download incompleto"
            ),
            (store(directory, bundled: v1, geometry: full.prefix(full.count / 2)), "verifica del catalogo: formato dei dati cambiato"),
            (store(directory, bundled: v1, geometry: full, status: 503), "geometrie Tutor: risposta HTTP 503"),
            (
                store(
                    directory, bundled: v1, geometry: full,
                    census: try JSONSerialization.data(withJSONObject: ["recordsTotal": 9, "data": [["modello_dispositivo": "Tutor"]]])),
                "verifica del catalogo: download incompleto"
            ),
            (store(directory, bundled: v1, geometry: geometry([("S", 44.0, 44.1)])), "verifica del catalogo: molte meno tratte"),
        ]
        for (catalog, reason) in broken {
            let before = catalog.current.updated
            await catalog.refresh()
            precondition(catalog.failure?.hasPrefix("L’aggiornamento è arrivato malconcio (" + reason) == true, catalog.failure ?? "")
            precondition(catalog.current.updated == before)
            let kept = try Data(contentsOf: file)
            precondition(kept == saved)
        }
        // A corrupted file on disk falls back to the bundle.
        try Data("{\"routes\":".utf8).write(to: file)
        precondition(store(directory, bundled: v1, geometry: nil).current.updated == v1.updated)
        try saved.write(to: file)

        // Update while driving S: exit moved 5 km further, or S removed; T exists only in the new catalog.
        for (label, update) in [
            ("uscita spostata", [("S", 44.0, 44.15), ("T", 44.12, 44.2), ("U", 45.0, 45.05), ("V", 45.1, 45.15)]),
            ("tratta eliminata", [("T", 44.12, 44.2), ("U", 45.0, 45.05), ("V", 45.1, 45.15)]),
        ] {
            try saved.write(to: file)  // each drive enters S on the first catalog
            try await drive(through: update, label: label, directory: directory, bundled: v1)
        }
        try await learnedChecks(bundled: v1)
        approachChecks(v1)
        gateEventChecks(v1)
        tunnelChecks()
        print(
            "OK · catalogo: prima apertura offline, download interrotto, troncato, HTTP 503, censimento incompleto, catalogo ridotto, file corrotto"
        )
    }

    static func drive(through update: [(String, Double, Double)], label: String, directory: URL, bundled: RouteCatalog) async throws {
        let catalog = store(directory, bundled: bundled, geometry: geometry(update))
        precondition(catalog.current.routes.count == 4, label)
        let start = Date(timeIntervalSince1970: 2_000_000)
        let step = 140 / 3.6 / 111_132.0  // latitude degrees per second at 140 km/h
        func fix(_ t: Int) -> Reading {
            Reading(
                CLLocation(
                    coordinate: .init(latitude: 43.99 + Double(t) * step, longitude: 11), altitude: 0,
                    horizontalAccuracy: 4, verticalAccuracy: 4, timestamp: start.addingTimeInterval(Double(t))))
        }
        var trip = Trip(start: start)
        trip.mode = .automatic
        var gate: Reading?
        var alerts: [(String, Int)] = []
        // Mirrors LocationSession.locationManager(_:didUpdateLocations:).
        func advance(_ range: ClosedRange<Int>) {
            for t in range {
                let point = fix(t), before = trip.totalMeters
                trip.ingest(point, now: point.time)
                if let gate { trip.detect(in: catalog.current, from: gate, to: point, previousMeters: before) }
                gate = point
                let total = trip.totalMeters
                if trip.route?.sample(totalMeters: total, at: point.time, alertMinutes: 1) == true {
                    alerts.append((trip.route?.sectionID ?? "", t))
                }
            }
        }
        advance(0...60)
        precondition(trip.route?.sectionID == "A99-S", label)
        let entry = trip.route!.start, aboveSince = trip.route!.aboveSince
        precondition(trip.reset(at: start.addingTimeInterval(45), event: UUID()))
        let intervalStart = trip.intervalStart

        await catalog.refresh()
        precondition(catalog.failure == nil && catalog.current.routes.contains { $0.id == "A99-T" }, label)
        // Relaunch from the checkpoint, as LocationSession.init does; the gate fix is not persisted.
        trip = try JSONDecoder().decode(Trip.self, from: JSONEncoder().encode(trip))
        trip.suspend()
        gate = nil
        precondition(trip.route?.start == entry && trip.route?.aboveSince == aboveSince && trip.intervalStart == intervalStart, label)

        advance(61...420)
        let closed = trip.completedRoutes?.first
        precondition(closed?.name == "A99 · Nord S → Fine S" && closed?.partial == false, label)
        let gateDistance = CLLocation(latitude: 44.0, longitude: 11).distance(from: CLLocation(latitude: 44.1, longitude: 11))
        precondition(abs(closed!.interval.meters - gateDistance) < 40, label)
        precondition(abs(closed!.interval.average! - 140) < 0.5, label)
        // One alert for S, one minute after its average went above 130, unaffected by the update and relaunch.
        precondition(alerts.filter { $0.0 == "A99-S" }.map(\.1) == [Int(aboveSince!.timeIntervalSince(start)) + 60], label)
        precondition(trip.route?.sectionID == "A99-T", "il prossimo ingresso usa il nuovo catalogo")
        precondition(abs(trip.totalMeters - fix(0).location.distance(from: fix(420).location)) < 5, "distanza continua")
        precondition(trip.intervals.count == 1 && !trip.partial, label)
        print(
            "OK · aggiornamento in tratta (\(label)): uscita all’ingresso, \(String(format: "%.1f", closed!.interval.average!)) km/h, avviso unico, Reset e ripristino continui"
        )
    }

    /// Sections marked while driving and confirmations of unverified ones outlive updates and relaunches.
    static func learnedChecks(bundled: RouteCatalog) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "portal-learned-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let lines = [("S", 44.0, 44.1), ("U", 45.0, 45.05), ("V", 45.1, 45.15), ("X", 45.2, 45.25)]
        let start = Date(timeIntervalSince1970: 3_000_000)
        func track(_ lon: Double, _ from: Double, _ to: Double) -> [Reading] {
            stride(from: from, through: to, by: 0.0005).enumerated().map { i, lat in
                Reading(
                    CLLocation(
                        coordinate: .init(latitude: lat, longitude: lon), altitude: 0, horizontalAccuracy: 5,
                        verticalAccuracy: 5, timestamp: start.addingTimeInterval(Double(i) * 1.5)))
            }
        }
        precondition(
            RouteCatalog.Section.learned(track: track(12, 44.0, 44.002), entryCourse: 0, exitCourse: 0, at: start) == nil, "too short")
        let mine = RouteCatalog.Section.learned(track: track(12, 44.0, 44.05), entryCourse: 0, exitCourse: 0, at: start)!
        let copy = RouteCatalog.Section.learned(track: track(11, 44.0, 44.1), entryCourse: 0, exitCourse: 0, at: start)!
        precondition(mine.centerline.count == 2 && mine.id.hasPrefix("U-"))

        let first = store(directory, bundled: bundled, geometry: geometry(lines, unverified: ["X"]))
        await first.refresh()
        precondition(first.unconfirmed == 1 && first.current.routes.first { $0.id == "A99-X" }?.verified == false)
        try first.learn(mine)
        try first.learn(copy)
        try first.confirm("A99-X")
        try first.confirm("A99-S")  // verified sections need no confirmation
        precondition(first.unconfirmed == 0 && first.confirmed == ["A99-X"])
        precondition(first.active.routes.count == 5 && first.redundant == 1, "the copy of S stays paused")

        // Relaunch, then a catalog update that drops X and moves nothing else: marks and confirmations stay.
        let relaunched = store(directory, bundled: bundled, geometry: geometry(Array(lines.prefix(3))))
        precondition(relaunched.learned.count == 2 && relaunched.confirmed == ["A99-X"])
        await relaunched.refresh()
        precondition(relaunched.failure == nil && relaunched.current.routes.count == 3)
        precondition(relaunched.learned.count == 2 && relaunched.active.routes.contains { $0.id == mine.id })

        // The marked section is recognised from its entry and closes at its exit.
        var trip = Trip(start: start)
        trip.mode = .automatic
        var gate: Reading?
        for (i, point) in track(12, 43.999, 44.052).enumerated() {
            let fix = Reading(
                CLLocation(
                    coordinate: .init(latitude: point.latitude, longitude: 12), altitude: 0, horizontalAccuracy: 4,
                    verticalAccuracy: 4, timestamp: start.addingTimeInterval(Double(i))))
            let before = trip.totalMeters
            trip.ingest(fix, now: fix.time)
            if let gate { trip.detect(in: relaunched.active, from: gate, to: fix, previousMeters: before) }
            gate = fix
        }
        precondition(trip.completedRoutes?.first?.name == mine.name && trip.completedRoutes?.first?.partial == false)
        try relaunched.forget(copy.id)
        precondition(store(directory, bundled: bundled, geometry: nil).learned.map(\.id) == [mine.id])
        print("OK · tratte segnate e confermate: salvate, riconosciute, conservate dopo riavvio e aggiornamento, doppie in pausa")
    }

    /// Gates and a bend inside tunnels: entry and exit are found when GPS returns, the distance follows the section line.
    static func tunnelChecks() {
        let start = Date(timeIntervalSince1970: 6_000_000)
        // North 2,224 m from the entry, then east 1,601 m to the exit: a right-angle bend.
        let east = 111_320 * cos(44.02 * .pi / 180)
        let section = RouteCatalog.Section(
            id: "T-1", name: "Galleria", entry: .init(latitude: 44.0, longitude: 11.0, bearing: 0),
            exit: .init(latitude: 44.02, longitude: 11.02, bearing: 90), centerline: [[11.0, 44.0], [11.0, 44.02], [11.02, 44.02]])
        let catalog = RouteCatalog(version: "t", updated: start, routes: [section])
        let length = section.length, approach = 1_112.0
        func place(_ s: Double) -> (Double, Double) {
            let on = s - approach
            if on < 2_224 { return (44.0 + on / 111_320, 11.0) }
            return (44.02, 11.0 + (on - 2_224) / east)
        }
        // 30 m/s; no fixes across the entry, the bend and the exit.
        let tunnels: [ClosedRange<Double>] = [800...1_600, 2_500...3_800, 4_300...5_000]
        var trip = Trip(start: start)
        trip.mode = .automatic
        var shares: [Double] = []
        var gate: Reading?
        for t in 0...180 {
            let s = Double(t) * 30
            if tunnels.contains(where: { $0.contains(s) && $0.lowerBound != s && $0.upperBound != s }) { continue }
            let (lat, lon) = place(s)
            let fix = Reading(
                CLLocation(
                    coordinate: .init(latitude: lat, longitude: lon), altitude: 0, horizontalAccuracy: 4, verticalAccuracy: 4,
                    timestamp: start.addingTimeInterval(Double(t))))
            let meters = trip.totalMeters
            trip.ingest(fix, now: fix.time)
            if let gate { trip.detect(in: catalog, from: gate, to: fix, previousMeters: meters) }
            gate = fix
            let total = trip.totalMeters
            _ = trip.route?.sample(totalMeters: total, at: fix.time)
            if let share = trip.sectionProgress() { shares.append(share) }
        }
        // The ring and the Live Activity: share of the section behind, also while GPS is missing.
        precondition(shares.count > 40 && zip(shares, shares.dropFirst()).allSatisfy { $0 <= $1 + 1e-9 })
        precondition(shares.first! < 0.2 && shares.last! > 0.8 && shares.allSatisfy { (0...1).contains($0) })
        precondition(trip.sectionProgress() == nil, "no section, no progress")
        var inside = Trip(start: start)
        inside.route = RouteMeasure(start: start, initialMeters: 0, section: section)
        precondition(inside.sectionProgress(extra: length / 2).map { abs($0 - 0.5) < 1e-9 } == true)
        precondition(inside.sectionProgress(extra: length * 2) == 1)
        print("OK · avanzamento nella tratta: cresce, resta tra 0 e 1, continua con la stima")
        guard let result = trip.completedRoutes?.first else { preconditionFailure("section not recognised through the tunnels") }
        let entry = approach / 30, exit = (approach + length) / 30
        precondition(abs(result.interval.start.timeIntervalSince(start) - entry) < 0.5, "entry \(result.interval.start)")
        precondition(abs(result.interval.end.timeIntervalSince(start) - exit) < 0.5, "exit \(result.interval.end)")
        precondition(abs(result.interval.meters - length) < 25, "\(result.interval.meters) m of \(length)")
        precondition(abs((result.interval.average ?? 0) - 108) < 1 && !result.partial, "\(result.interval) \(result.partial)")
        print(
            "OK · gallerie: ingresso, curva e uscita senza GPS, \(Int(length)) m lungo la tratta, media \(result.interval.average!.formatted(.number.precision(.fractionLength(1)))) km/h"
        )
    }

    /// The Live Activity hears "Entrata varco" and "Uscita varco" on the last fix before each gate, not one fix late.
    static func gateEventChecks(_ catalog: RouteCatalog) {
        let start = Date(timeIntervalSince1970: 5_000_000)
        let step = 140 / 3.6 / 111_132.0
        var banners: [GateWatch.Banner] = []
        func run(lead: Double, northbound: Bool = true) -> [(Double, String)] {
            var trip = Trip(start: start)
            trip.mode = .automatic
            var watch = GateWatch()
            var gate: Reading?
            var events: [(Double, String)] = []
            for t in 0...340 {
                let lat = northbound ? 43.99 + Double(t) * step : 44.11 - Double(t) * step
                let fix = Reading(
                    CLLocation(
                        coordinate: .init(latitude: lat, longitude: 11), altitude: 0, horizontalAccuracy: 4, verticalAccuracy: 4,
                        timestamp: start.addingTimeInterval(Double(t))))
                let before = trip.route, meters = trip.totalMeters
                trip.ingest(fix, now: fix.time)
                if let gate { trip.detect(in: catalog, from: gate, to: fix, previousMeters: meters) }
                gate = fix
                if let event = watch.gateEvent(
                    before: before, after: trip.route, fix: fix, course: northbound ? 0 : 180, speed: 140 / 3.6,
                    routes: catalog.routes, lead: lead)
                {
                    events.append((lat, event))
                    banners.append(GateWatch.banner(for: event, before: before, now: trip.route, closed: trip.completedRoutes?.last))
                }
                let total = trip.totalMeters
                _ = trip.route?.sample(totalMeters: total, at: fix.time)
            }
            return events
        }
        let early = run(lead: 1.5)
        precondition(early.map(\.1) == ["Entrata varco", "Uscita varco"], "\(early)")
        precondition(banners[0].seconds == 30 && banners[0].average == nil)
        precondition(banners[1].seconds == 60 && abs((banners[1].average ?? 0) - 140) < 0.5, "exit shows the section average")
        banners.removeAll()
        _ = run(lead: 0)
        precondition(banners.count == 2 && abs((banners[1].average ?? 0) - 140) < 0.5, "at detection: the closed section")
        print("OK · scritte varco: durate e media della tratta chiusa")
        // Announced on the fix just before each gate (latitude 44.0 and 44.1), within one second of travel.
        precondition(early[0].0 < 44.0 && 44.0 - early[0].0 <= step * 1.5 && early[1].0 < 44.1 && 44.1 - early[1].0 <= step * 1.5)
        let late = run(lead: 0)
        precondition(late.map(\.1) == ["Entrata varco", "Uscita varco"] && late[0].0 > 44.0 && late[1].0 > 44.1, "fallback on detection")
        precondition(run(lead: 1.5, northbound: false).isEmpty, "wrong direction")
        precondition(
            GateWatch.seconds(
                to: catalog.routes[0].entry,
                from: Reading(
                    CLLocation(
                        coordinate: .init(latitude: 43.9997, longitude: 11.0004), altitude: 0, horizontalAccuracy: 4,
                        verticalAccuracy: 4, timestamp: start)), course: 0, speed: 30) == nil, "another lane, about 32 m aside")
        print(
            "OK · entrata e uscita varco: annunciate sull’ultimo rilevamento prima del portale, ripiego sul rilevamento, senso opposto escluso"
        )
    }

    /// One notice about 1 km before entry and exit, in the direction of travel only.
    static func approachChecks(_ catalog: RouteCatalog) {
        let start = Date(timeIntervalSince1970: 4_000_000)
        let s = catalog.routes.first { $0.id == "A99-S" }!
        func fix(_ lat: Double, _ t: Int) -> Reading {
            Reading(
                CLLocation(
                    coordinate: .init(latitude: lat, longitude: 11), altitude: 0, horizontalAccuracy: 5,
                    verticalAccuracy: 5, timestamp: start.addingTimeInterval(Double(t))))
        }
        var watch = GateWatch()
        var heard: [(Int, String)] = []
        for t in 0...400 {
            let lat = 43.98 + Double(t) * 0.00035
            let active = lat > 44.0 && lat < 44.1 ? s : nil
            if let notice = watch.check(fix(lat, t), course: 0, routes: catalog.routes, active: active) { heard.append((t, notice.title)) }
        }
        precondition(heard.map(\.1) == ["Inizio tratta tra 1 km", "Fine tratta tra 1 km"], "\(heard)")
        // First notice once the entry is within 1 km (latitude 43.991), the second within 1 km of the exit.
        precondition(
            abs(43.98 + Double(heard[0].0) * 0.00035 - 43.991) < 0.0005 && abs(43.98 + Double(heard[1].0) * 0.00035 - 44.091) < 0.0005)
        var opposite = GateWatch()
        for t in 0...100 {
            precondition(
                opposite.check(fix(44.11 - Double(t) * 0.00035, t), course: 180, routes: catalog.routes, active: nil) == nil,
                "wrong direction")
        }
        print("OK · preavviso portali: inizio e fine tratta a 1 km, una volta, solo nel senso di marcia")
    }

    /// Builds from Data/Routes.geojson and today's census, and prints the effective coverage.
    static func live(writeBundle: Bool) async throws {
        let geometry = try Data(contentsOf: URL(fileURLWithPath: "Data/Routes.geojson"))
        let census = try RouteCatalog.complete(await URLSession.shared.data(from: RouteCatalog.censusURL))
        let bundle = URL(fileURLWithPath: "Portal/Resources/RouteCatalog.json")
        let previous = try? RouteCatalog.decode(Data(contentsOf: bundle))
        let catalog = try RouteCatalog.build(geometry: geometry, census: census, previous: previous, at: .now)
        print(
            "LIVE · versione \(catalog.version) · \(catalog.routes.count) tratte riconoscibili \(catalog.recognised) · censite MIT \(catalog.census)"
        )
        print(
            "LIVE · strade: \(catalog.roads.joined(separator: ", ")) · da confermare \(catalog.routes.filter { $0.verified == false }.count)"
        )
        let raw = try JSONSerialization.jsonObject(with: geometry) as! [String: Any]
        let lines = (raw["features"] as! [Any]).count
        precondition(catalog.routes.count == lines, "\(catalog.routes.count) sezioni su \(lines) linee")
        if writeBundle { try catalog.encoded().write(to: bundle, options: .atomic) }
        // The app's own path into a scratch folder, with the real census response.
        let scratch = FileManager.default.temporaryDirectory.appending(path: "portal-live-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: scratch) }
        let app = CatalogStore(directory: scratch, bundled: previous ?? catalog) { url in
            url == RouteCatalog.geometryURL ? response(geometry) : try await URLSession.shared.data(from: url)
        }
        await app.refresh()
        precondition(app.failure == nil, app.failure ?? "")
        print("OK · aggiornamento reale come nell’app: \(app.current.routes.count) tratte, versione \(app.current.version)")
    }
}
