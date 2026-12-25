import AppIntents

// LiveActivityIntent lets iOS start the Live Activity although the car connects with the iPhone locked.
struct ConnectPortal: LiveActivityIntent {
    static let title: LocalizedStringResource = "Avvia Portal con CarPlay"
    static let description = IntentDescription("Fa partire la misura Automatica Tutor quando ti colleghi a CarPlay.")
    @Dependency private var session: LocationSession
    @MainActor func perform() async throws -> some IntentResult {
        session.carConnected()
        return .result()
    }
}

struct DisconnectPortal: AppIntent {
    static let title: LocalizedStringResource = "Disconnetti Portal da CarPlay"
    @Dependency private var session: LocationSession
    @MainActor func perform() async throws -> some IntentResult {
        session.carDisconnected()
        return .result()
    }
}

struct MarkGate: AppIntent {
    static let title: LocalizedStringResource = "Segna portale"
    static let description = IntentDescription(
        "Segna il portale sotto cui stai passando: prima l’ingresso, poi l’uscita. Salviamo la tratta e dal passaggio dopo la riconosciamo da soli."
    )
    @Dependency private var session: LocationSession
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(session.markGate())")
    }
}

struct PortalShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ConnectPortal(), phrases: ["Avvia la misura CarPlay con \(.applicationName)"],
            shortTitle: "Avvia con CarPlay", systemImageName: "car")
        AppShortcut(
            intent: DisconnectPortal(), phrases: ["Disconnetti CarPlay da \(.applicationName)"],
            shortTitle: "Disconnetti CarPlay", systemImageName: "car")
        AppShortcut(
            intent: MarkGate(), phrases: ["Segna un portale con \(.applicationName)"],
            shortTitle: "Segna portale", systemImageName: "mappin.and.ellipse")
    }
}
