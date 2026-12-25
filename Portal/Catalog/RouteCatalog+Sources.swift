import Foundation

extension RouteCatalog {
    /// Built by Tools/routes.py from the MIT census and OpenStreetMap, published with the source code under the ODbL.
    static let geometryURL = URL(string: "https://raw.githubusercontent.com/thevladdo/Portal/main/Data/Routes.geojson")!
    static let censusURL = URL(string: "https://velox.mit.gov.it/dispositivi/data?draw=1&start=0&length=-1")!

    enum Invalid: Error {
        case response(Int), incomplete, structure, shrunk
        var reason: String {
            switch self {
            case .response(let status): String(localized: "risposta HTTP \(status)")
            case .incomplete: String(localized: "download incompleto")
            case .structure: String(localized: "dati non riconosciuti")
            case .shrunk: String(localized: "molte meno tratte della copia locale")
            }
        }
    }

    private struct Features: Decodable {
        let features: [Feature]
        struct Feature: Decodable {
            let id: String
            let properties: [String: String?]
            let geometry: Geometry
        }
        struct Geometry: Decodable { let type: String; let coordinates: [[Double]] }
    }
    private struct Census: Decodable {
        let recordsTotal: Int
        let data: [Device]
        struct Device: Decodable { let modelloDispositivo: String?, tipoDispositivo: String?, note: String? }
    }

    /// Rejects HTTP errors and bodies shorter than the declared length.
    static func complete(_ response: (Data, URLResponse)) throws -> Data {
        guard let http = response.1 as? HTTPURLResponse else { throw Invalid.response(0) }
        guard http.statusCode == 200 else { throw Invalid.response(http.statusCode) }
        // A compressed body declares its encoded length, which need not match the decoded bytes URLSession returns.
        let encoded = (http.value(forHTTPHeaderField: "Content-Encoding") ?? "identity").lowercased() != "identity"
        let declared = http.expectedContentLength
        guard encoded || declared <= 0 || Int64(response.0.count) == declared else { throw Invalid.incomplete }
        return response.0
    }

    static func system(model: String?, kind: String?, note: String?) -> String? {
        let model = (model ?? "").lowercased()
        if model.contains("vergilius") { return "Vergilius" }
        if model.contains("sicve") { return "SICVe" }
        if model.contains("tutor") { return "Tutor" }
        let text = ((kind ?? "") + " " + (note ?? "")).lowercased()
        return text.range(of: #"velocit(à|a'?) media|istantanea e media"#, options: .regularExpression) != nil ? "Altri" : nil
    }

    /// Builds and validates a full catalog. Throws instead of returning a partial one.
    static func build(geometry: Data, census: Data, previous: RouteCatalog?, at date: Date) throws -> RouteCatalog {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let devices = try decoder.decode(Census.self, from: census)
        // The MIT endpoint is chunked: the declared total is the only completeness check.
        guard devices.recordsTotal > 0, devices.data.count == devices.recordsTotal else { throw Invalid.incomplete }
        var counts: [String: Int] = [:]
        for d in devices.data {
            if let s = system(model: d.modelloDispositivo, kind: d.tipoDispositivo, note: d.note) { counts[s, default: 0] += 1 }
        }

        var sections: [Section] = []
        for feature in try JSONDecoder().decode(Features.self, from: geometry).features {
            func p(_ key: String) -> String? { feature.properties[key] ?? nil }
            // Every usable line becomes a section; unverified ones are flagged and confirmed by a clean drive.
            guard feature.geometry.type == "LineString" else { continue }
            let line = feature.geometry.coordinates
            guard line.count >= 2, line.allSatisfy({ $0.count >= 2 && (6...19).contains($0[0]) && (35...48).contains($0[1]) }),
                let first = line.first, let last = line.last, meters(first, last) > 200
            else { continue }
            let ahead = line.first(where: { meters(first, $0) >= 20 }) ?? line[1]
            let behind = line.last(where: { meters($0, last) >= 20 }) ?? line[line.count - 2]
            func place(_ key: String) -> String {
                (p(key) ?? "?").replacingOccurrences(of: #"\s+Dir\..*$"#, with: "", options: .regularExpression)
            }
            let road = p("highway") ?? ""
            let kind = p("system").flatMap { system(model: $0, kind: $0, note: nil) } ?? "Tutor"
            let section = Section(
                id: road + "-" + feature.id, name: p("name") ?? "\(road) · \(place("start")) → \(place("end"))",
                system: kind, road: road, verified: p("verified") == "yes",
                entry: Gate(latitude: first[1], longitude: first[0], bearing: bearing(first, ahead)),
                exit: Gate(latitude: last[1], longitude: last[0], bearing: bearing(behind, last)),
                centerline: simplify(line, tolerance: 12))
            sections.append(section)
        }
        guard !sections.isEmpty, Set(sections.map(\.id)).count == sections.count else { throw Invalid.structure }
        if let previous, !previous.routes.isEmpty {
            // A truncated but parseable source must not replace a much larger catalog.
            guard sections.count * 2 >= previous.routes.count,
                counts.values.reduce(0, +) * 2 >= previous.census.values.reduce(0, +)
            else { throw Invalid.shrunk }
        }
        // Whole seconds, so the ISO 8601 file round-trips to the same date.
        var next = RouteCatalog(
            version: "", updated: Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down)), census: counts, routes: sections)
        next.version = try fingerprint(next)
        return next
    }

    private static func fingerprint(_ catalog: RouteCatalog) throws -> String {
        var copy = catalog
        copy.version = ""; copy.updated = .distantPast
        // FNV-1a: the same content keeps the same version across checks.
        let hash = try copy.encoded().reduce(UInt64(0xcbf29ce484222325)) { ($0 ^ UInt64($1)) &* 0x100000001b3 }
        return String(String(hash, radix: 16).suffix(8))
    }

    private static func offset(_ a: [Double], _ b: [Double]) -> (x: Double, y: Double) {
        ((b[0] - a[0]) * 111_320 * cos(a[1] * .pi / 180), (b[1] - a[1]) * 111_320)
    }
    private static func meters(_ a: [Double], _ b: [Double]) -> Double { let d = offset(a, b); return hypot(d.x, d.y) }
    private static func bearing(_ a: [Double], _ b: [Double]) -> Double {
        let d = offset(a, b)
        return ((atan2(d.x, d.y) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360) * 10).rounded() / 10
    }
    // Douglas–Peucker in local metres.
    static func simplify(_ line: [[Double]], tolerance: Double) -> [[Double]] {
        guard line.count > 2, let first = line.first, let last = line.last else { return line }
        let base = offset(first, last), length = hypot(base.x, base.y)
        var worst = 0, distance = 0.0
        for i in 1..<(line.count - 1) {
            let p = offset(first, line[i])
            let d = length > 0 ? abs(p.x * base.y - p.y * base.x) / length : hypot(p.x, p.y)
            if d > distance { worst = i; distance = d }
        }
        guard distance > tolerance else { return [first, last] }
        return Array(simplify(Array(line[...worst]), tolerance: tolerance).dropLast())
            + simplify(Array(line[worst...]), tolerance: tolerance)
    }
}
