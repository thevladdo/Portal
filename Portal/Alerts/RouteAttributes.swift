@preconcurrency import ActivityKit
import Foundation

struct RouteAttributes: ActivityAttributes {
    let routeID: UUID
    let name: String
    struct ContentState: Codable, Hashable {
        let average: Double?
        let sample: Date?
        let above: Bool
        // Optional so activities started by an older build still decode.
        var banner: String? = nil
        var inSection: Bool? = nil
        var title: String? = nil
        var bannerUntil: Date? = nil
        var calibrated: Bool? = nil
        // Average of the section just closed, in the shown scale: present only on an exit banner.
        var bannerAverage: Double? = nil
        // True while GPS is missing and the average continues at the last speed.
        var estimated: Bool? = nil
        // Metres driven and still to drive, share of the section behind, and when the shown stretch began.
        var meters: Double? = nil
        var remaining: Double? = nil
        var progress: Double? = nil
        var started: Date? = nil
        // Started by CarPlay, waiting for 10 km/h.
        var parked: Bool? = nil
    }
}
