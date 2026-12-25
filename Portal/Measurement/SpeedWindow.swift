import CoreLocation

/// GPS speed averaged over the last 5 seconds, in km/h: smooths the decimal jitter without waiting for it to settle.
struct SpeedWindow {
    private var samples: [(Date, Double)] = []
    mutating func ingest(_ fix: CLLocation, now: Date) {
        guard samples.last.map({ fix.timestamp > $0.0 }) ?? true else { return }
        // A negative speedAccuracy means unknown (the Simulator, some fixes on device), which is still usable.
        guard (0...40).contains(fix.horizontalAccuracy), fix.speedAccuracy <= 1.5,
            fix.speed > 0, (0...3).contains(now.timeIntervalSince(fix.timestamp))
        else {
            samples.removeAll()
            return
        }
        if let last = samples.last, fix.timestamp.timeIntervalSince(last.0) > 2.5 { samples.removeAll() }
        samples.removeAll { fix.timestamp.timeIntervalSince($0.0) > 5 }
        samples.append((fix.timestamp, fix.speed * 3.6))
    }
    func average(at now: Date) -> Double? {
        // A view's timeline tick can fall slightly before the newest fix, so only staleness is bounded.
        guard let last = samples.last, now.timeIntervalSince(last.0) <= 3 else { return nil }
        return samples.map(\.1).reduce(0, +) / Double(samples.count)
    }
}
