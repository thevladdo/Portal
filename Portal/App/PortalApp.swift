import AppIntents
import SwiftUI

@main
struct PortalApp: App {
    private let preferences: UserDefaults
    @State private var garage: Garage
    @State private var session: LocationSession

    init() {
        var store = UserDefaults.standard
        var history = HistoryStore()
        #if DEBUG
            // UI tests exercise relaunches in a separate suite from the installed app.
            if let testCase = ProcessInfo.processInfo.environment["PORTAL_TEST_SUITE"] {
                let suite = "com.portalapp.test." + testCase
                if let isolated = UserDefaults(suiteName: suite) {
                    let folder = URL.applicationSupportDirectory.appending(path: "Tests/" + testCase)
                    if ProcessInfo.processInfo.arguments.contains("--fresh-store") {
                        isolated.removePersistentDomain(forName: suite)
                        try? FileManager.default.removeItem(at: folder)
                    }
                    store = isolated
                    history = HistoryStore(directory: folder)
                    if ProcessInfo.processInfo.arguments.contains("--sample-data") { Self.seedSamples(store, history) }
                }
            }
        #endif
        preferences = store
        _garage = State(initialValue: Garage(store: store))
        let session = LocationSession(preferences: store, historyStore: history)
        _session = State(initialValue: session)
        AppDependencyManager.shared.add(dependency: session)
    }

    #if DEBUG
        /// README screenshots: a few drives on the A1 and a calibrated generic car, never the user's own data.
        private static func seedSamples(_ store: UserDefaults, _ history: HistoryStore) {
            let calendar = Calendar.current
            let today = calendar.startOfDay(for: .now)
            func interval(_ start: Date, minutes: Double, km: Double) -> [String: Any] {
                [
                    "start": start.timeIntervalSinceReferenceDate,
                    "end": start.addingTimeInterval(minutes * 60).timeIntervalSinceReferenceDate,
                    "meters": km * 1000, "measured": true,
                ]
            }
            func at(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
                calendar.date(byAdding: DateComponents(day: -day, hour: hour, minute: minute), to: today)!
            }
            func route(_ name: String, _ start: Date, _ minutes: Double, _ km: Double) -> [String: Any] {
                ["name": name, "interval": interval(start, minutes: minutes, km: km), "partial": false]
            }
            let morning = at(0, 8, 12)
            let drives: [[String: Any]] = [
                [
                    "total": interval(morning, minutes: 64, km: 112.8), "partial": false, "mode": "automatic", "intervals": [],
                    "routes": [
                        route("A1 · Milano Sud → Lodi", morning.addingTimeInterval(540), 9.6, 19.4),
                        route("A1 · Lodi → Casale", morning.addingTimeInterval(1140), 6.8, 13.9),
                        route("A1 · Fiorenzuola → Fidenza", morning.addingTimeInterval(2400), 8.9, 17.6),
                    ],
                ],
                [
                    "total": interval(at(1, 18, 40), minutes: 23, km: 31.5), "partial": false, "mode": "manual",
                    "intervals": [interval(at(1, 18, 47), minutes: 6.5, km: 12.1)], "routes": [],
                ],
                [
                    "total": interval(at(1, 7, 55), minutes: 41, km: 68.2), "partial": false, "mode": "automatic", "intervals": [],
                    "routes": [route("A1 · Parma → Campegine", at(1, 8, 9), 8.7, 17.2)],
                ],
                [
                    "total": interval(at(3, 17, 20), minutes: 52, km: 88.4), "partial": false, "mode": "automatic", "intervals": [],
                    "routes": [],
                ],
            ]
            if let data = try? JSONSerialization.data(withJSONObject: drives),
                let summaries = try? JSONDecoder().decode([TripSummary].self, from: data)
            {
                try? history.save(summaries)
            }
            var car = Vehicle(make: "Fiat", model: "Tipo", engine: "1.6 Multijet", tire: "205/55 R16")
            for (gps, dashboard) in [(48.7, 53.0), (91.6, 98.0), (118.9, 126.0), (128.2, 136.0)] {
                _ = car.add(gps: gps, dashboard: dashboard)
            }
            struct Saved: Encodable { let vehicles: [Vehicle]; let selected: UUID }
            store.set(try? JSONEncoder().encode(Saved(vehicles: [car], selected: car.id)), forKey: "portal.garage")
            store.set("Alex", forKey: "portal.name")
        }
    #endif

    var body: some Scene {
        WindowGroup {
            PortalRoot(session: session).defaultAppStorage(preferences).environment(garage)
                // The last valid copy is already loaded; this only looks for a newer one, once a day.
                .task { await session.catalog.refreshIfStale() }
        }
    }
}
