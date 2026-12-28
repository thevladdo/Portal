import CoreLocation

/// GPS speed averaged over the last 5 seconds, in km/h: smooths the decimal jitter without waiting for it to settle.
/// It takes every fix the trip average takes, so a measurement that runs always has a speed to calibrate with.
struct SpeedWindow {
    private var samples: [(time: Date, speed: Double)] = []
    private var anchor: CLLocation?
    mutating func ingest(_ fix: CLLocation, now: Date) {
        guard (0...40).contains(fix.horizontalAccuracy), fix.timestamp <= now.addingTimeInterval(1),
            fix.timestamp > (anchor?.timestamp ?? .distantPast)
        else { return }
        var speed = fix.speed
        // In some cars iOS gives no speed, or a rough one, for minutes on end: then distance over time stands in for it.
        // A negative speedAccuracy means unknown (the Simulator, some fixes on device), which is still usable.
        if speed < 0 || fix.speedAccuracy > 1.5 {
            guard let anchor else { self.anchor = fix; return }
            let moved = fix.distance(from: anchor), elapsed = fix.timestamp.timeIntervalSince(anchor.timestamp)
            // Under the noise the anchor stays, as in Trip, so a parked car doesn't seem to move.
            guard moved >= max(3, (fix.horizontalAccuracy + anchor.horizontalAccuracy) * 0.5), moved <= elapsed * 85 else { return }
            speed = moved / elapsed
        }
        anchor = fix
        guard speed > 0 else { samples.removeAll(); return }
        samples.removeAll { fix.timestamp.timeIntervalSince($0.time) > 5 }
        samples.append((fix.timestamp, speed * 3.6))
    }
    func average(at now: Date) -> Double? {
        // A view's timeline tick can fall slightly before the newest fix, so only staleness is bounded.
        guard let last = samples.last, now.timeIntervalSince(last.time) <= 5 else { return nil }
        return samples.map(\.speed).reduce(0, +) / Double(samples.count)
    }
}
