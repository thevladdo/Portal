import ActivityKit
import SwiftUI
import UserNotifications

struct PermissionsSheet: View {
    let session: LocationSession
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @AppStorage("portal.routeAlerts") private var audible = false
    @AppStorage("portal.askedAlways") private var askedAlways = false
    @State private var notifications: UNAuthorizationStatus = .notDetermined
    @State private var liveActivities = ActivityAuthorizationInfo().areActivitiesEnabled

    private var location: (LocalizedStringKey, Bool) {
        switch session.permission {
        case .notDetermined: ("Da consentire", false)
        case .denied, .restricted: ("Non attiva", false)
        default:
            !session.precise
                ? ("Approssimativa", false)
                : session.permission == .authorizedAlways ? ("Sempre · precisa", true) : ("Mentre usi l’app", false)
        }
    }
    private var alerts: (LocalizedStringKey, Bool) {
        switch notifications {
        case .notDetermined: ("Da consentire", false)
        case .denied: ("Disattivate", false)
        default: ("Attive", true)
        }
    }
    // The next useful step; iOS shows each permission prompt only once, after that only Settings can change it.
    private var next: (LocalizedStringKey, () -> Void)? {
        if session.permission == .notDetermined { return ("Consenti la posizione", session.requestPermission) }
        if notifications == .notDetermined {
            return (
                "Consenti le notifiche",
                {
                    Task {
                        audible = await PortalNotifications.request(); notifications = await PortalNotifications.status()
                    }
                }
            )
        }
        if session.permission == .authorizedWhenInUse && session.precise && !askedAlways {
            return (
                "Consenti posizione Sempre",
                {
                    askedAlways = true; session.requestAlways()
                }
            )
        }
        if location.1 && alerts.1 && liveActivities { return nil }
        return ("Apri Impostazioni di Portal", { open(UIApplication.openSettingsURLString) })
    }
    private func open(_ link: String) { if let url = URL(string: link) { openURL(url) } }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Ti chiediamo tre permessi, ed ecco perché.").foregroundStyle(Color.portalSoft).padding(.horizontal, 12)
                settingsGroup {
                    row(
                        "Posizione", "location.fill", location,
                        note: "Precisa per misurare, Sempre per partire con CarPlay a schermo bloccato."
                    ) {
                        open(UIApplication.openSettingsURLString)
                    }
                    Divider()
                    row("Notifiche", "bell.badge.fill", alerts, note: "Per il suono, quando la media resta sopra 130 km/h.") {
                        open(UIApplication.openNotificationSettingsURLString)
                    }
                    Divider()
                    row(
                        "Live Activity", "car.rear.waves.up", liveActivities ? ("Attive", true) : ("Disattivate", false),
                        note: "Media e portali, su CarPlay e a schermo bloccato."
                    ) {
                        open(UIApplication.openSettingsURLString)
                    }
                }
                Spacer(minLength: 0)
                if let next {
                    Button(next.0, action: next.1).buttonStyle(PortalPrimaryButton())
                } else {
                    Label("Tutto pronto", systemImage: "checkmark.circle.fill").font(.headline)
                        .frame(maxWidth: .infinity)
                }
            }
            .foregroundStyle(Color.portalInk).padding(.horizontal, 8).padding(.vertical, 12)
            .navigationTitle("Permessi iPhone").navigationBarTitleDisplayMode(.inline)
            .toolbar { backButton { dismiss() } }
        }
        .tint(.portalInk).presentationDetents([.large])
        .task(id: scenePhase) {
            liveActivities = ActivityAuthorizationInfo().areActivitiesEnabled
            notifications = await PortalNotifications.status()
        }
    }

    private func row(
        _ title: LocalizedStringKey, _ icon: String, _ state: (LocalizedStringKey, Bool), note: LocalizedStringKey,
        edit: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .top, spacing: 14) {
            PortalIcon(icon)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Label(state.0, systemImage: state.1 ? "checkmark.circle.fill" : "exclamationmark.circle")
                    .font(.subheadline).foregroundStyle(state.1 ? Color.portalInk : .portalLimit)
                Text(note).font(.footnote).foregroundStyle(Color.portalSoft)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Modifica", action: edit).buttonStyle(PortalQuietButton(height: 40))
        }
        .accessibilityElement(children: .combine)
    }
}
