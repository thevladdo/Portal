import Foundation
import Observation

@MainActor @Observable
final class CatalogStore {
    private(set) var current: RouteCatalog
    private(set) var checking = false
    private(set) var failure: String?
    private(set) var lastCheck: Date?
    // Kept in their own file, so no catalog update can drop them.
    private struct Learned: Codable { var sections: [RouteCatalog.Section] = []; var confirmed: [String] = [] }
    private(set) var learned: [RouteCatalog.Section] = []
    // Unverified official sections driven cleanly from entry to exit.
    private(set) var confirmed: Set<String> = []
    @ObservationIgnored private let file: URL
    @ObservationIgnored private let learnedFile: URL
    @ObservationIgnored private let fetch: @Sendable (URL) async throws -> (Data, URLResponse)

    init(
        directory: URL = .applicationSupportDirectory, bundled: RouteCatalog = .bundled,
        fetch: @escaping @Sendable (URL) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(from: $0) }
    ) {
        file = directory.appending(path: "RouteCatalog.json")
        learnedFile = directory.appending(path: "LearnedRoutes.json")
        self.fetch = fetch
        if let data = try? Data(contentsOf: learnedFile), let saved = try? JSONDecoder().decode(Learned.self, from: data) {
            learned = saved.sections
            confirmed = Set(saved.confirmed)
        }
        // Load the last valid copy at once; an app update can ship a newer bundle.
        if let data = try? Data(contentsOf: file), let saved = try? RouteCatalog.decode(data), saved.updated >= bundled.updated {
            current = saved
        } else {
            current = bundled
        }
    }

    /// The catalog used for recognition: official sections plus learned ones the official data does not already cover.
    var active: RouteCatalog {
        var catalog = current
        catalog.routes += learned.filter { mine in !current.routes.contains { $0.duplicates(mine) } }
        return catalog
    }
    var redundant: Int { learned.count - (active.routes.count - current.routes.count) }

    var unconfirmed: Int { current.routes.filter { $0.verified == false && !confirmed.contains($0.id) }.count }

    func learn(_ section: RouteCatalog.Section) throws { try save(learned + [section], confirmed) }
    func forget(_ id: String) throws { try save(learned.filter { $0.id != id }, confirmed) }
    /// Called after a clean entry-to-exit pass; only unverified official sections need it.
    func confirm(_ id: String) throws {
        guard !confirmed.contains(id), current.routes.contains(where: { $0.id == id && $0.verified == false }) else { return }
        try save(learned, confirmed.union([id]))
    }
    private func save(_ sections: [RouteCatalog.Section], _ ids: Set<String>) throws {
        try FileManager.default.createDirectory(at: learnedFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(Learned(sections: sections, confirmed: ids.sorted())).write(to: learnedFile, options: .atomic)
        learned = sections
        confirmed = ids
    }

    /// At launch: one check a day is enough, about 3 MB each; the button in Copertura still forces it.
    func refreshIfStale(now: Date = .now) async {
        guard now.timeIntervalSince(current.updated) >= 86_400 else { return }
        await refresh()
    }

    /// Downloads both sources, validates the whole catalog, then replaces the file and the live copy.
    func refresh() async {
        guard !checking else { return }
        checking = true
        defer { checking = false; lastCheck = .now }
        var step = String(localized: "geometrie Tutor")
        do {
            async let geometry = fetch(RouteCatalog.geometryURL)
            async let census = fetch(RouteCatalog.censusURL)
            let g = try RouteCatalog.complete(await geometry)
            step = String(localized: "censimento MIT")
            let c = try RouteCatalog.complete(await census)
            step = String(localized: "verifica del catalogo")
            let previous = current
            let next = try await Task.detached(priority: .utility) {
                try RouteCatalog.build(geometry: g, census: c, previous: previous, at: .now)
            }.value
            step = String(localized: "salvataggio")
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try next.encoded().write(to: file, options: .atomic)
            current = next
            failure = nil
        } catch let error as URLError
            where [.notConnectedToInternet, .networkConnectionLost, .timedOut, .dataNotAllowed].contains(error.code)
        {
            failure = String(localized: "Sei offline · usiamo la copia che hai già")
        } catch {
            let reason =
                switch error {
                case let invalid as RouteCatalog.Invalid: invalid.reason
                case is DecodingError: String(localized: "formato dei dati cambiato")
                default: error.localizedDescription
                }
            failure = String(localized: "L’aggiornamento è arrivato malconcio (\(step): \(reason)) · usiamo la copia che hai già")
        }
    }
}
