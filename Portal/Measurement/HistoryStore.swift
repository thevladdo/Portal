import Foundation

/// Trip summaries in their own file, written atomically and migrated once from the preferences.
struct HistoryStore {
    let file: URL

    init(directory: URL = .applicationSupportDirectory) { file = directory.appending(path: "History.json") }

    func load(migrating preferences: UserDefaults) -> [TripSummary] {
        if let data = try? Data(contentsOf: file) {
            if let saved = try? JSONDecoder().decode([TripSummary].self, from: data) { return saved }
            // An unreadable file is set aside, not overwritten by the next save.
            let aside = file.deletingPathExtension().appendingPathExtension("damaged-\(Int(Date.now.timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: file, to: aside)
        }
        guard let data = preferences.data(forKey: "portal.history"),
            let migrated = try? JSONDecoder().decode([TripSummary].self, from: data)
        else { return [] }
        if (try? save(migrated)) != nil { preferences.removeObject(forKey: "portal.history") }
        return migrated
    }

    func save(_ history: [TripSummary]) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(history).write(to: file, options: .atomic)
    }
}
