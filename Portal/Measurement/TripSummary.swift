import Foundation

struct TripSummary: Codable, Identifiable {
    var id: Date { total.start }
    let total: IntervalResult
    let partial: Bool
    let mode: MeasurementMode
    let intervals: [IntervalResult]
    let routes: [RouteResult]

    init(trip: Trip, ended: Date) {
        total = IntervalResult(start: trip.start, end: ended, meters: trip.totalMeters, measured: trip.lastFix != nil)
        partial = trip.partial || trip.interrupted || trip.lastFix.map { ended.timeIntervalSince($0) > 15 } == true
        mode = trip.mode ?? .manual
        intervals = trip.intervals
        routes = trip.completedRoutes ?? []
    }
}
