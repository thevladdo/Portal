import SwiftUI
import UserNotifications

struct OnboardingView: View {
    let session: LocationSession
    /// Where Guida draws its ring, and how much of it is lit: one share per step.
    let ring: CGRect
    @Binding var progress: Double
    let finish: () -> Void
    @AppStorage("portal.name") private var name = ""
    @AppStorage("portal.routeAlerts") private var audible = false
    @AppStorage("portal.askedAlways") private var askedAlways = false
    @AppStorage("portal.theme") private var theme = PortalTheme.system
    @State private var notifications: UNAuthorizationStatus = .notDetermined
    @Environment(\.scenePhase) private var scenePhase
    @State private var draft = ""
    @State private var page = 0
    @State private var locked = false
    @State private var awaitingPermission = false
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var type
    @AccessibilityFocusState private var titleFocus: Bool
    @FocusState private var editing: Bool
    private let titles: [LocalizedStringKey] = [
        "Portal", "Come ti chiami?", "Chiaro o scuro?", "La tua posizione", "Avvisi di tratta", "CarPlay",
    ]
    private var last: Int { titles.count - 1 }
    private var wantsAlways: Bool { session.permission == .authorizedWhenInUse && !askedAlways }
    private var action: LocalizedStringKey {
        switch page {
        case 0, 1, 2: "Continua"
        case 3:
            if session.canMeasure {
                "Continua"
            } else if session.authorized {
                "Usa posizione precisa"
            } else if session.permission == .denied || session.permission == .restricted {
                "Apri Impostazioni"
            } else {
                "Attiva la posizione"
            }
        case 4:
            switch notifications {
            case .notDetermined: "Attiva le notifiche"
            case .denied: "Apri Impostazioni"
            default: "Continua"
            }
        default: wantsAlways ? "Consenti posizione Sempre" : "Entra in Portal"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Everything under the ring; the step itself lives inside it.
            Color.clear.frame(height: type.isAccessibilitySize ? 56 : max(56, ring.maxY + 14))
            ScrollView {
                VStack(spacing: 8) {
                    Text(page == 0 ? "La tua velocità media,\na colpo d’occhio." : titles[page])
                        .font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader).accessibilityFocused($titleFocus)
                        .accessibilityValue("Passaggio \(page + 1) di \(titles.count)")
                    explanation.font(.callout).foregroundStyle(Color.portalInk.opacity(0.88))
                }
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity).padding(.horizontal, 28)
                .id(page).transition(FocusPull(depth: 0, travel: 26))
            }
            .scrollBounceBehavior(.basedOnSize).scrollIndicators(.hidden)
            HStack(spacing: 8) {
                if page > 0 {
                    Button {
                        move(to: page - 1)
                    } label: {
                        Image(systemName: "chevron.backward").font(.system(size: 20, weight: .medium)).frame(width: 72, height: 72)
                            .background(Color.portalQuiet, in: .circle).contentShape(.circle)
                    }
                    .buttonStyle(.plain).accessibilityLabel("Indietro").transition(.scale.combined(with: .opacity))
                }
                Button(action: advance) { Text(action).contentTransition(.opacity) }.buttonStyle(PortalPrimaryButton(height: 72))
            }
            .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 6)
        }
        .overlay {
            if !type.isAccessibilitySize {
                symbol.frame(width: ring.width * 0.76, height: ring.height * 0.6).position(x: ring.midX, y: ring.midY)
            }
        }
        .overlay(alignment: .topTrailing) {
            if (page < last && page != 2) || wantsAlways {
                Button(page == 0 ? "Salta" : "Più tardi") {
                    if page == 0 || page == last { complete() } else { move(to: page + 1) }
                }
                .buttonStyle(PortalQuietButton(plain: true)).foregroundStyle(Color.portalInk)
                .glassEffect(.regular.interactive(), in: .capsule).padding(.trailing, 16)
            }
        }
        .foregroundStyle(Color.portalInk)
        .disabled(locked)
        .onAppear { draft = name }
        .task(id: page) {
            do {
                try await Task.sleep(for: .milliseconds(420))
                locked = false
                // The field accepts the keyboard only once it is enabled again.
                try await Task.sleep(for: .milliseconds(80))
                if page == 1 { editing = true } else { titleFocus = true }
            } catch {}
        }
        .onChange(of: session.canMeasure) { _, allowed in
            if page == 3 && awaitingPermission && allowed { move(to: 4) }
        }
        .task(id: scenePhase) { notifications = await PortalNotifications.status() }
        .sensoryFeedback(.impact(weight: .light), trigger: page)
    }

    /// The step as the ring shows it.
    @ViewBuilder private var symbol: some View {
        Group {
            switch page {
            case 0: Text(verbatim: "Portal").font(.system(size: 56, weight: .semibold)).tracking(-1.5)
            case 1:
                TextField("Nome da mostrare", text: $draft, prompt: Text("Il tuo nome").foregroundStyle(Color.portalSoft))
                    .font(.system(size: 38, weight: .semibold)).multilineTextAlignment(.center).minimumScaleFactor(0.5)
                    .textContentType(.givenName).textInputAutocapitalization(.words)
                    .focused($editing).submitLabel(.continue).onSubmit { advance() }.tint(.portalInk)
                    .accessibilityLabel("Nome da mostrare")
            case 2:
                Image(systemName: theme == .system ? "circle.lefthalf.filled" : theme == .light ? "sun.max" : "moon.stars")
                    .contentTransition(.symbolEffect(.replace))
            case 3: Image(systemName: "location")
            case 4: Image(systemName: "speaker.wave.2")
            default: Image(systemName: "car")
            }
        }
        .font(.system(size: 76, weight: .light)).lineLimit(1).accessibilityHidden(page != 1)
        // Nearer to the lens than the words, so it moves more.
        .id(page).transition(FocusPull(depth: 0.3))
    }

    @ViewBuilder private var explanation: some View {
        switch page {
        case 0: EmptyView()
        case 1:
            if type.isAccessibilitySize {
                TextField("Nome da mostrare", text: $draft).textContentType(.givenName).focused($editing).onSubmit { advance() }
                    .padding(16).background(Color.portalCell, in: .capsule)
            }
            Text("Così sappiamo chi salutare. Il nome resta su questo iPhone.")
        case 2:
            Text("Nel dubbio, Automatico segue l’iPhone. Lo cambi quando vuoi dalle impostazioni.")
            HStack(spacing: 4) {
                ForEach(PortalTheme.allCases, id: \.self) { choice in
                    let selected = theme == choice
                    Button {
                        withAnimation(.snappy(duration: 0.3)) { theme = choice }
                    } label: {
                        Text(choice.title).font(.body.weight(selected ? .semibold : .medium)).lineLimit(1).minimumScaleFactor(0.7)
                            .foregroundStyle(selected ? Color.portalInk : .portalSoft)
                            .padding(.horizontal, 16).frame(minHeight: 44).contentShape(.capsule)
                    }
                    .buttonStyle(.plain).glassEffect(selected ? .regular.interactive() : .identity, in: .capsule)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.top, 8)
        case 3:
            Text("Il GPS conta i chilometri, noi ricaviamo la velocità media. Con la posizione approssimativa tireremmo a indovinare.")
            if session.authorized && !session.precise {
                Label("Posizione approssimativa", systemImage: "location.circle")
            } else if session.permission == .denied || session.permission == .restricted {
                Label("Posizione non attiva", systemImage: "location.slash")
            }
        case 4:
            Text(
                "Se la media di tratta resta sopra 130 km/h per 5 minuti, senti un suono, anche su CarPlay. I minuti li scegli nelle impostazioni."
            )
            if notifications == .denied { Label("Notifiche disattivate", systemImage: "bell.slash") }
        default:
            Text(
                "Con la posizione Sempre, la misura può partire quando ti colleghi all’auto, anche a schermo bloccato. L’automazione si crea in Impostazioni, Avvio con CarPlay."
            )
        }
    }

    private func advance() {
        guard !locked else { return }
        switch page {
        case 0: move(to: 1)
        case 1:
            name = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            move(to: 2)
        case 2: move(to: 3)
        case 3:
            if session.canMeasure { move(to: 4); return }
            awaitingPermission = true
            if session.permission == .denied || session.permission == .restricted {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } else {
                session.requestPermission()
            }
        case 4:
            switch notifications {
            case .notDetermined:
                locked = true
                Task {
                    audible = await PortalNotifications.request()
                    notifications = await PortalNotifications.status()
                    locked = false
                    move(to: 5)
                }
            case .denied:
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
            default: move(to: 5)
            }
        default:
            if wantsAlways { askedAlways = true; session.requestAlways() } else { complete() }
        }
    }
    private func move(to next: Int) {
        guard !locked else { return }
        locked = true; editing = false; awaitingPermission = false
        withAnimation(reduced ? .easeInOut(duration: 0.2) : .portalCamera) { page = next }
        withAnimation(.easeInOut(duration: reduced ? 0.2 : 0.8)) { progress = Double(next) / Double(titles.count) }
    }
    private func complete() {
        guard !locked else { return }
        locked = true
        finish()
    }
}
