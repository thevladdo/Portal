import Foundation

/// The route catalog: georeferenced sections Portal can recognise, plus the MIT census by system.
struct RouteCatalog: Codable, Sendable {
    var version: String
    var updated: Date
    // MIT average-speed devices by system, georeferenced or not.
    var census: [String: Int] = [:]
    var routes: [Section]
    // The ODbL asks for the notice inside the database too.
    var attribution: String? = "© OpenStreetMap contributors, ODbL 1.0 (https://opendatacommons.org/licenses/odbl/1-0/)"

    struct Section: Codable, Sendable {
        let id: String, name: String
        var system = "Tutor", road = ""
        // false: gates not matched to a mapped gantry or milestone. nil (older files) counts as verified.
        var verified: Bool? = nil
        let entry: Gate, exit: Gate
        // GeoJSON position order is longitude, latitude. Lines are simplified to 12 m.
        let centerline: [[Double]]
        func isOnRoute(_ fix: Reading) -> Bool { locate(fix).offset <= 150 }
        /// Metres along the centerline to the closest point, and the fix's distance from it.
        func locate(_ fix: Reading) -> (along: Double, offset: Double) {
            let eastScale = 111_320 * cos(fix.latitude * .pi / 180)
            var best = (along: 0.0, offset: Double.infinity), walked = 0.0
            for (a, b) in zip(centerline, centerline.dropFirst()) where a.count == 2 && b.count == 2 {
                let x = (fix.longitude - a[0]) * eastScale, y = (fix.latitude - a[1]) * 111_320
                let dx = (b[0] - a[0]) * eastScale, dy = (b[1] - a[1]) * 111_320
                let length = hypot(dx, dy)
                guard length > 0 else { continue }
                let t = min(1, max(0, (x * dx + y * dy) / (length * length)))
                let offset = hypot(x - t * dx, y - t * dy)
                if offset < best.offset { best = (walked + t * length, offset) }
                walked += length
            }
            return best
        }
        var length: Double {
            zip(centerline, centerline.dropFirst()).reduce(0) { sum, pair in
                let (a, b) = pair
                guard a.count == 2, b.count == 2 else { return sum }
                return sum + hypot((b[0] - a[0]) * 111_320 * cos(a[1] * .pi / 180), (b[1] - a[1]) * 111_320)
            }
        }
        /// Distance driven between two fixes measured along the section, when both lie on it.
        func distance(from a: Reading, to b: Reading) -> Double? {
            let start = locate(a), end = locate(b)
            guard start.offset <= 150, end.offset <= 150 else { return nil }
            return max(0, end.along - start.along)
        }
    }
    struct Gate: Codable, Sendable {
        let latitude: Double, longitude: Double, bearing: Double
        // Intersect the directed gate line between two good consecutive fixes.
        func crossing(_ from: Reading, _ to: Reading) -> Double? {
            let dt = to.time.timeIntervalSince(from.time)
            guard (0.1...8).contains(dt), (0...18).contains(from.accuracy), (0...18).contains(to.accuracy) else { return nil }
            let a = project(from), b = project(to)
            let advance = b.along - a.along
            guard a.along < 0, b.along >= 0, advance > 2,
                abs(b.side - a.side) < advance * 0.6, advance <= dt * 75
            else { return nil }
            let fraction = -a.along / advance
            return abs(a.side + fraction * (b.side - a.side)) <= 14 ? fraction : nil
        }
        /// Metres ahead of the gate along its bearing (negative before it) and to its side.
        func project(_ p: Reading) -> (along: Double, side: Double) {
            let angle = bearing * .pi / 180
            let x = (p.longitude - longitude) * 111_320 * cos(latitude * .pi / 180)
            let y = (p.latitude - latitude) * 111_320
            return (x * sin(angle) + y * cos(angle), x * cos(angle) - y * sin(angle))
        }
    }

    var recognised: [String: Int] { Dictionary(routes.map { ($0.system, 1) }, uniquingKeysWith: +) }
    var roads: [String] {
        Set(routes.map(\.road)).filter { !$0.isEmpty }
            .sorted { $0.compare($1, options: .numeric) == .orderedAscending }
    }

    static let bundled: Self = {
        guard let url = Bundle.main.url(forResource: "RouteCatalog", withExtension: "json"),
            let data = try? Data(contentsOf: url), let pilot = try? decode(data)
        else { return Self(version: "—", updated: .distantPast, routes: []) }
        return pilot
    }()

    static func decode(_ data: Data) throws -> Self {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let catalog = try decoder.decode(Self.self, from: data)
        guard !catalog.routes.isEmpty else { throw Invalid.structure }
        return catalog
    }
    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(self)
    }
}
