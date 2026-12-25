import Foundation

struct CalibrationPoint: Codable, Identifiable, Equatable {
    var id = UUID()
    var gps: Double
    let dashboard: Double
    /// Diameter in mm of the tyres it was read with; nil when their size was unknown.
    var tire: Double? = nil
}

struct Vehicle: Codable, Identifiable, Equatable {
    var id = UUID()
    var make = "", model = "", engine = "", year = "", tire = ""
    var points: [CalibrationPoint] = []
    var showEstimate = true
    var title: String {
        let name = [make, model].filter { !$0.isEmpty }.joined(separator: " ")
        return name.isEmpty ? String(localized: "Il mio veicolo") : name
    }
    /// The points as the tyres fitted now would give them: a speedometer counts wheel turns, so a taller
    /// wheel reaches the same reading at a proportionally higher true speed.
    var fitted: [CalibrationPoint] {
        guard let now = diameterMM else { return points }
        return points.map { point in
            var point = point
            if let then = point.tire { point.gps *= now / then }
            return point
        }
    }
    /// Ties the points to their tyres when a new version of the vehicle is saved. With `corrected` the size was
    /// only mistyped: the points read with it move to the right one.
    mutating func settlePoints(from old: Vehicle?, corrected: Bool) {
        let before = old?.diameterMM
        for i in points.indices {
            if corrected, points[i].tire == nil || points[i].tire == before {
                points[i].tire = diameterMM
            } else if points[i].tire == nil {
                points[i].tire = before ?? diameterMM
            }
        }
    }
    /// UN Regulation 39 keeps a speedometer between the true speed and 10 % + 4 km/h above it; 2 km/h more
    /// for the reading itself. Outside, the figure was probably mistyped.
    static func plausible(gps: Double, dashboard: Double) -> Bool { (gps - 2...gps * 1.1 + 6).contains(dashboard) }

    /// Least-squares line `dashboard = slope × gps + offset` over every point: speedometers read a percentage
    /// above true speed plus a fixed margin, which the regulation keeps between 0 and 4 km/h. The bound matters
    /// with points at similar speeds, where a rounded km/h would tilt the line.
    var calibration: (slope: Double, offset: Double)? {
        let points = fitted
        guard !points.isEmpty else { return nil }
        let n = Double(points.count)
        let sx = points.reduce(0) { $0 + $1.gps }, sy = points.reduce(0) { $0 + $1.dashboard }
        let sxx = points.reduce(0) { $0 + $1.gps * $1.gps }, sxy = points.reduce(0) { $0 + $1.gps * $1.dashboard }
        let spread = n * sxx - sx * sx
        let free = spread > 1e-6 ? (sy - (n * sxy - sx * sy) / spread * sx) / n : 0
        let offset = min(4, max(0, free))
        return ((sxy - offset * sx) / sxx, offset)
    }

    /// The line used to show speeds in dashboard scale, when the driver chose to and points exist.
    var displayLine: (slope: Double, offset: Double)? { showEstimate ? calibration : nil }
    /// A GPS speed as this vehicle's dashboard would read it, or unchanged without a calibration.
    func displayed(_ speed: Double) -> Double {
        guard let line = displayLine, speed >= 1 else { return speed }
        return line.slope * speed + line.offset
    }

    func dashboard(atGPS speed: Double) -> Double? {
        guard let line = calibration, speed.isFinite, speed >= 0 else { return nil }
        return speed < 1 ? 0 : line.slope * speed + line.offset
    }

    var diameterMM: Double? {
        let size = tire.uppercased().filter { !$0.isWhitespace }
        let parts = size.components(separatedBy: CharacterSet(charactersIn: "/R"))
        guard parts.count == 3, size.contains("/"), size.contains("R"),
            let w = Int(parts[0]), let a = Int(parts[1]), let rim = Int(parts[2]),
            (95...405).contains(w), (20...90).contains(a), (10...30).contains(rim),
            size == "\(w)/\(a)R\(rim)"
        else { return nil }
        return Double(rim) * 25.4 + 2 * Double(w * a) / 100
    }
    static let maxPoints = 10
    mutating func add(gps: Double, dashboard: Double) -> Bool {
        guard points.count < Self.maxPoints, gps.isFinite, gps > 0, (1...350).contains(dashboard) else { return false }
        points.append(CalibrationPoint(gps: gps, dashboard: dashboard, tire: diameterMM))
        return true
    }
}
