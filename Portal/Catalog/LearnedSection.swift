import CoreLocation

extension RouteCatalog.Section {
    /// A section georeferenced from two marks under its gantries and the fixes driven between them.
    static func learned(track: [Reading], entryCourse: Double, exitCourse: Double, at date: Date) -> Self? {
        guard let first = track.first, let last = track.last, (0...360).contains(entryCourse), (0...360).contains(exitCourse),
            last.location.distance(from: first.location) >= 300
        else { return nil }
        let line = RouteCatalog.simplify(track.map { [$0.longitude, $0.latitude] }, tolerance: 12)
        return Self(
            id: "U-" + UUID().uuidString,
            name: String(localized: "Tratta segnata · \(date.formatted(date: .abbreviated, time: .shortened))"),
            system: "Segnata", road: "",
            entry: .init(latitude: first.latitude, longitude: first.longitude, bearing: entryCourse),
            exit: .init(latitude: last.latitude, longitude: last.longitude, bearing: exitCourse),
            centerline: line)
    }
    /// True when both gates lie within 150 m of another section's gates.
    func duplicates(_ other: Self) -> Bool {
        func near(_ a: RouteCatalog.Gate, _ b: RouteCatalog.Gate) -> Bool {
            CLLocation(latitude: a.latitude, longitude: a.longitude).distance(
                from: CLLocation(latitude: b.latitude, longitude: b.longitude)) <= 150
        }
        return near(entry, other.entry) && near(exit, other.exit)
    }
}
