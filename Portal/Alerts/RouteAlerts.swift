@preconcurrency import ActivityKit
import Foundation
import OSLog
import UserNotifications

@MainActor
final class RouteAlerts: NSObject, UNUserNotificationCenterDelegate {
    private var activity: Activity<RouteAttributes>?
    private var lastState: RouteAttributes.ContentState?
    private var pending: Task<Void, Never>?
    private var banner: (text: String, until: Date, average: Double?)?
    private let store: UserDefaults

    init(store: UserDefaults, restoring id: UUID?) {
        self.store = store
        super.init()
        UNUserNotificationCenter.current().delegate = self
        for existing in Activity<RouteAttributes>.activities {
            if existing.attributes.routeID == id {
                activity = existing
            } else {
                Task { await existing.end(nil, dismissalPolicy: .immediate) }
            }
        }
    }

    /// One activity per measurement (`session`): sections only change its content, because iOS refuses to start
    /// a new Live Activity while Portal runs in the background.
    func sync(
        _ route: RouteMeasure?, name: String, session: UUID?, inSection: Bool, alert: Bool = false, estimated: Bool = false,
        meters: Double? = nil, progress: Double? = nil, parked: Bool = false
    ) {
        if let current = activity, current.activityState == .ended || current.activityState == .dismissed {
            activity = nil
            lastState = nil
        }
        if activity?.attributes.routeID != session {
            let old = activity
            let previous = pending
            pending = Task {
                await previous?.value; await old?.end(nil, dismissalPolicy: .immediate)
            }
            activity = nil
            lastState = nil
        }
        guard let route, let session else { return }
        if let shown = banner, shown.until <= .now { banner = nil }
        // Dashboard scale when calibrated; `above` stays on the real average the Tutor measures.
        let line = store.array(forKey: "portal.dashboardLine") as? [Double]
        func scaled(_ average: Double) -> Double {
            guard let line, line.count == 2, average >= 1 else { return average }
            return line[0] * average + line[1]
        }
        let state = RouteAttributes.ContentState(
            average: route.average.map(scaled), sample: route.sampleTime, above: (route.average ?? 0) > 130,
            banner: banner?.text, inSection: inSection, title: name, bannerUntil: banner?.until, calibrated: line != nil,
            bannerAverage: banner?.average.map(scaled), estimated: estimated, meters: meters,
            remaining: progress.flatMap { share in route.section.map { $0.length * (1 - share) } }, progress: progress,
            started: route.start, parked: parked)
        let stale = [route.sampleTime?.addingTimeInterval(15), banner?.until].compactMap { $0 }.min()
        let content = ActivityContent(state: state, staleDate: stale)
        if activity == nil, ActivityAuthorizationInfo().areActivitiesEnabled {
            do {
                activity = try Activity.request(attributes: RouteAttributes(routeID: session, name: name), content: content, pushType: nil)
            } catch { Logger().debug("Live Activity: \(error.localizedDescription)") }
        }
        let minutes = max(1, store.integer(forKey: "portal.alertMinutes"))
        let audible = alert && store.bool(forKey: "portal.routeAlerts")
        guard let activity, activity.activityState == .active || activity.activityState == .stale else {
            if audible {
                post(String(localized: "Media di tratta oltre 130"), String(localized: "Sei sopra 130 km/h di media da \(minutes) min."))
            }
            return
        }
        // Deliver boundary changes immediately and refresh the stale date between GPS fixes.
        let elapsed = (state.sample ?? .distantPast).timeIntervalSince(lastState?.sample ?? .distantPast)
        guard
            audible || lastState == nil || state.above != lastState?.above || (state.average == nil) != (lastState?.average == nil)
                || state.banner != lastState?.banner || state.title != lastState?.title || state.inSection != lastState?.inSection
                || state.estimated != lastState?.estimated || state.parked != lastState?.parked
                || elapsed >= 8
        else { return }
        lastState = state
        let previous = pending
        pending = Task {
            await previous?.value
            let alert =
                audible
                ? AlertConfiguration(
                    title: "Media di tratta oltre 130", body: "Sei sopra 130 km/h di media da \(minutes) min.", sound: .default) : nil
            await activity.update(content, alertConfiguration: alert)
        }
    }
    /// Shown on the Live Activity for a few seconds, on whichever activity the next sync drives.
    func announce(_ gate: GateWatch.Banner) {
        banner = (gate.title, Date.now.addingTimeInterval(gate.seconds), gate.average)
    }
    /// Gate approach: through the Live Activity when one is running, so it reaches CarPlay, otherwise a notification.
    func notice(_ title: String, _ body: String) {
        guard store.bool(forKey: "portal.gateNotices") else { return }
        guard let activity, let state = lastState, activity.activityState == .active || activity.activityState == .stale else {
            post(title, body)
            return
        }
        let content = ActivityContent(state: state, staleDate: state.sample?.addingTimeInterval(15))
        let previous = pending
        pending = Task {
            await previous?.value
            await activity.update(content, alertConfiguration: AlertConfiguration(title: "\(title)", body: "\(body)", sound: .default))
        }
    }
    private func post(_ title: String, _ body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completion: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completion([.sound, .banner])
    }
}
