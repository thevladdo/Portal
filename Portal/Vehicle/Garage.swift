import Foundation
import Observation

@MainActor @Observable
final class Garage {
    private struct Collection: Codable { var vehicles: [Vehicle]; var selected: UUID }
    private let store: UserDefaults
    private var catalog: Collection {
        didSet {
            if let data = try? JSONEncoder().encode(catalog) { store.set(data, forKey: "portal.garage") }
            publishDisplayLine()
        }
    }
    init(store: UserDefaults) {
        self.store = store
        let first = Vehicle()
        if let data = store.data(forKey: "portal.garage"), let saved = try? JSONDecoder().decode(Collection.self, from: data),
            saved.vehicles.contains(where: { $0.id == saved.selected })
        {
            catalog = saved
        } else {
            catalog = Collection(vehicles: [first], selected: first.id)
        }
        publishDisplayLine()
    }
    // The Live Activity runs outside the garage: it reads the same line from the shared preferences.
    private func publishDisplayLine() {
        if let line = current.displayLine {
            store.set([line.slope, line.offset], forKey: "portal.dashboardLine")
        } else {
            store.removeObject(forKey: "portal.dashboardLine")
        }
    }
    var all: [Vehicle] { catalog.vehicles }
    var current: Vehicle { catalog.vehicles.first { $0.id == catalog.selected } ?? catalog.vehicles[0] }
    func select(_ vehicle: Vehicle) { catalog.selected = vehicle.id }
    func save(_ vehicle: Vehicle, corrected: Bool = false) {
        var next = catalog, vehicle = vehicle
        vehicle.settlePoints(from: all.first { $0.id == vehicle.id }, corrected: corrected)
        if let index = next.vehicles.firstIndex(where: { $0.id == vehicle.id }) {
            next.vehicles[index] = vehicle
        } else {
            next.vehicles.append(vehicle); next.selected = vehicle.id
        }
        catalog = next
    }
    func removeCurrent() {
        guard all.count > 1 else { return }
        let remaining = all.filter { $0.id != current.id }
        catalog = Collection(vehicles: remaining, selected: remaining[0].id)
    }
}
