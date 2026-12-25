import SwiftUI
import UserNotifications

struct PortalSettings: View {
    let session: LocationSession
    let close: () -> Void
    let onboarding: () -> Void
    let demo: () -> Void
    @Environment(Garage.self) private var garage
    @Environment(\.openURL) private var openURL
    @AppStorage("portal.name") private var name = ""
    @AppStorage("portal.routeAlerts") private var audible = false
    @AppStorage("portal.alertMinutes") private var minutes = 5
    @AppStorage("portal.keepHistory") private var keepHistory = true
    @AppStorage("portal.gateNotices") private var gateNotices = true
    @AppStorage("portal.theme") private var theme = PortalTheme.system
    @State private var authorizationError = false
    @State private var permissions = false

    var body: some View {
        NavigationStack {
            HeroPage(height: 168) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(garage.current.title).font(.system(size: 34, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.6)
                        let detail = [garage.current.engine, garage.current.tire].filter { !$0.isEmpty }.joined(separator: " · ")
                        if !detail.isEmpty { Text(verbatim: detail).font(.subheadline) }
                    }
                    Spacer(minLength: 12)
                    NavigationLink {
                        VehiclesPage()
                    } label: {
                        Image(systemName: "arrow.up.right").font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Color.portalOnSolid).frame(width: 56, height: 56)
                            .background(Color.portalSolid, in: .circle)
                    }
                    .buttonStyle(PortalPress()).accessibilityLabel("Veicoli e pneumatici")
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.horizontal, 24).padding(.bottom, 40)
            } content: {
                HStack(spacing: 3) {
                    tile("Calibrazione tachimetro", "gauge.with.dots.needle.67percent") {
                        CalibrationPage(session: session)
                    } figure: {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(verbatim: garage.current.points.count.formatted()).font(.portalNumber(42, weight: .medium))
                            Text(verbatim: "/\(Vehicle.maxPoints)").font(.headline.weight(.medium)).opacity(0.75)
                        }
                    } drawing: {
                        Drawn { drawn in
                            CalibrationSpark(points: garage.current.points, drawn: drawn ? 1 : 0)
                                .animation(.portalCamera.speed(0.6).delay(0.3), value: drawn)
                        }.frame(width: 84, height: 48)
                    }
                    tile("Tratte e copertura", PortalIcon.gantry) {
                        CatalogPage(catalog: session.catalog)
                    } figure: {
                        Text(verbatim: session.catalog.active.routes.count.formatted()).font(.portalNumber(42, weight: .medium))
                    } drawing: {
                        CoverageDots(catalog: session.catalog.current).frame(width: 54, height: 44)
                    }
                }
                settingsGroup {
                    Toggle(
                        isOn: Binding(
                            get: { audible },
                            set: { enabled in
                                if !enabled { audible = false; return }
                                Task {
                                    let allowed =
                                        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]))
                                        ?? false
                                    audible = allowed
                                    authorizationError = !allowed
                                }
                            })
                    ) {
                        settingLabel(
                            "Avviso sonoro di tratta",
                            "Un suono quando la media resta sopra 130 km/h.")
                    }
                    if audible { MinutesSlider(minutes: $minutes) }
                }
                settingsGroup {
                    Toggle(isOn: $gateNotices) {
                        settingLabel(
                            "Preavviso portali a 1 km",
                            "In Automatica, prima che una tratta inizi o finisca."
                        )
                    }
                }
                settingsGroup { Toggle(isOn: $keepHistory) { settingLabel("Salva i viaggi nello storico") } }
                VStack(spacing: 6) {
                    Menu {
                        Picker("Aspetto", selection: $theme) {
                            ForEach(PortalTheme.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                    } label: {
                        SettingsRow("Aspetto", icon: "circle.lefthalf.filled") {
                            HStack(spacing: 6) {
                                Text(theme.title); Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold))
                            }
                        }
                    }
                    SettingsRow("Nome da mostrare", icon: "person") {
                        TextField("Nome da mostrare", text: $name).textContentType(.givenName).multilineTextAlignment(.trailing)
                            .frame(minHeight: 44)
                    }
                    // iOS keeps the per-app language («Lingua preferita») in Portal's page of the Settings app.
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    } label: {
                        SettingsRow("Lingua", icon: "globe") {
                            HStack(spacing: 6) {
                                Text(
                                    Locale.current.localizedString(forLanguageCode: Locale.current.language.languageCode?.identifier ?? "")?
                                        .capitalized ?? "")
                                PortalChevron()
                            }
                        }
                    }
                    Button {
                        permissions = true
                    } label: {
                        SettingsRow("Permessi iPhone", icon: "lock") { PortalChevron() }
                    }
                    NavigationLink {
                        CarPlaySetup()
                    } label: {
                        SettingsRow("Avvio con CarPlay", icon: "car") { PortalChevron() }
                    }
                    Button(action: onboarding) { SettingsRow("Rivedi l’introduzione", icon: "sparkle") { PortalChevron() } }
                }
                .buttonStyle(PortalPress()).padding(.vertical, 12).padding(.leading, 14).padding(.trailing, 20).portalCard()
                #if DEBUG
                    if session.trip == nil {
                        Button("Prova una tratta simulata", action: demo).buttonStyle(PortalQuietButton())
                            .frame(maxWidth: .infinity).padding(.top, 14)
                    }
                #endif
            }
            .toggleStyle(PortalToggleStyle())
            .animation(.smooth(duration: 0.4), value: audible)
            .navigationTitle("Impostazioni")
            .toolbar { backButton(close) }
            .swipeBack(close)
            .sheet(isPresented: $permissions) { PermissionsSheet(session: session) }
            .alert("Le notifiche sono spente", isPresented: $authorizationError) {
                Button("Apri Impostazioni") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
                Button("Chiudi", role: .cancel) {}
            } message: {
                Text("Per sentire il suono, attivale dalle impostazioni dell’iPhone.")
            }
        }
        .onDisappear { name = name.trimmingCharacters(in: .whitespacesAndNewlines) }
    }
    private func tile<Destination: View, Figure: View, Drawing: View>(
        _ title: LocalizedStringKey, _ icon: String, @ViewBuilder destination: @escaping () -> Destination,
        @ViewBuilder figure: () -> Figure, @ViewBuilder drawing: () -> Drawing
    ) -> some View {
        NavigationLink {
            destination()
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    PortalIcon(icon)
                    Text(title).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading).lineLimit(2).minimumScaleFactor(0.7)
                }
                Spacer(minLength: 24)
                HStack(alignment: .bottom, spacing: 4) {
                    figure().lineLimit(1).minimumScaleFactor(0.6).layoutPriority(1)
                    Spacer(minLength: 0)
                    drawing().accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 144, alignment: .leading).padding(16).portalCard().contentShape(.rect)
        }
        .buttonStyle(PortalPress())
        .accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityAddTraits(.isButton)
    }
}

enum PortalTheme: String, CaseIterable {
    case system, light, dark
    var title: LocalizedStringKey {
        switch self {
        case .system: "Automatico"
        case .light: "Chiaro"
        case .dark: "Scuro"
        }
    }
    /// Puts the matching icon on the Home Screen; Automatico is the main icon, which follows the iPhone by itself.
    /// iOS confirms every change with its own alert, so an icon already in place is left alone.
    @MainActor func applyIcon() async {
        let icon: String? = self == .light ? "AppIconLight" : self == .dark ? "AppIconDark" : nil
        let app = UIApplication.shared
        guard app.supportsAlternateIcons, app.alternateIconName != icon else { return }
        // If iOS refuses, the next launch tries again.
        try? await app.setAlternateIconName(icon)
    }
    /// Sets the whole window at once. With a centre, the new theme opens from there like a wave.
    @MainActor func apply(from center: CGPoint? = nil) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let window = scenes.compactMap({ $0.keyWindow ?? $0.windows.first }).first else { return }
        let style: UIUserInterfaceStyle = self == .light ? .light : self == .dark ? .dark : .unspecified
        guard let center, !UIAccessibility.isReduceMotionEnabled, let old = window.snapshotView(afterScreenUpdates: false) else {
            window.overrideUserInterfaceStyle = style
            return
        }
        old.isUserInteractionEnabled = false
        window.addSubview(old)
        window.overrideUserInterfaceStyle = style
        func outside(_ radius: CGFloat) -> CGPath {
            let path = CGMutablePath()
            path.addRect(window.bounds)
            path.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            return path
        }
        let reach = hypot(max(center.x, window.bounds.width - center.x), max(center.y, window.bounds.height - center.y))
        let mask = CAShapeLayer()
        mask.fillRule = .evenOdd
        mask.path = outside(reach)
        old.layer.mask = mask
        CATransaction.begin()
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { old.removeFromSuperview() } }
        let wave = CABasicAnimation(keyPath: "path")
        wave.fromValue = outside(1)
        wave.toValue = outside(reach)
        wave.duration = 0.75
        wave.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        mask.add(wave, forKey: "wave")
        CATransaction.commit()
    }
}

/// How long the average may stay above 130 before the sound, as a glass capsule to drag.
private struct MinutesSlider: View {
    @Binding var minutes: Int
    @State private var origin: Int?
    private let knob: CGFloat = 150
    var body: some View {
        GeometryReader { geo in
            let travel = max(1, geo.size.width - knob - 10)
            HStack(spacing: 10) {
                Image(systemName: "speaker.wave.2").font(.system(size: 20, weight: .medium))
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(verbatim: minutes.formatted()).font(.portalNumber(24, weight: .medium)).contentTransition(.numericText())
                    Text("min").font(.footnote.weight(.medium)).opacity(0.75)
                }
            }
            .frame(width: knob).frame(maxHeight: .infinity)
            .background(Color.portalCell, in: .capsule)
            .overlay { Capsule().strokeBorder(Color.portalInk.opacity(0.62), lineWidth: 1.5) }
            .scaleEffect(origin == nil ? 1 : 1.05).animation(.spring(duration: 0.4, bounce: 0.4), value: origin == nil)
            .offset(x: 5 + travel * CGFloat(min(60, max(1, minutes)) - 1) / 59).padding(.vertical, 5)
            .animation(.snappy(duration: 0.2), value: minutes)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular, in: .capsule)
            .contentShape(.capsule)
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { drag in
                        let start = origin ?? minutes
                        origin = start
                        minutes = min(60, max(1, start + Int((drag.translation.width / travel * 59).rounded())))
                    }
                    .onEnded { _ in origin = nil })
        }
        .frame(height: 76)
        .sensoryFeedback(.selection, trigger: minutes)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Durata · \(minutes) min")
        .accessibilityAdjustableAction { direction in
            minutes = min(60, max(1, minutes + (direction == .increment ? 1 : -1)))
        }
    }
}

/// The calibration line in miniature: a pen crosses it and leaves the points behind.
nonisolated private struct CalibrationSpark: View, Animatable {
    let points: [CalibrationPoint]
    var drawn: Double
    var animatableData: Double {
        get { drawn }
        set { drawn = newValue }
    }
    @MainActor var body: some View {
        Canvas { context, size in
            func place(_ share: Double) -> CGPoint {
                CGPoint(x: 2 + (size.width - 4) * share, y: size.height - 3 - (size.height - 9) * share)
            }
            var line = Path()
            line.move(to: place(0)); line.addLine(to: place(drawn))
            context.stroke(line, with: .color(.portalInk.opacity(0.45)), lineWidth: 1.2)
            for (i, point) in points.enumerated() {
                let share = min(1, max(0, (point.gps - 30) / 120)), center = place(share)
                let r = (i == points.count - 1 ? 5 : 3) * min(1, max(0, (drawn - share * 0.8) * 5))
                context.fill(
                    Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)), with: .color(.portalInk))
            }
        }
    }
}

/// Twenty dots: the share of the census Portal can recognise.
private struct CoverageDots: View {
    let catalog: RouteCatalog
    var body: some View {
        let census = catalog.census.values.reduce(0, +)
        let lit = census > 0 ? min(20, Int((Double(catalog.routes.count) / Double(census) * 20).rounded())) : 0
        Drawn { drawn in
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(0..<4, id: \.self) { row in
                    GridRow {
                        ForEach(0..<5, id: \.self) { column in
                            let i = row * 5 + column
                            Circle().fill(Color.portalInk.opacity(drawn && i < lit ? 1 : 0.28)).frame(width: 5, height: 5)
                                .scaleEffect(drawn || i >= lit ? 1 : 0.3)
                                .animation(.spring(duration: 0.45, bounce: 0.5).delay(0.35 + 0.035 * Double(i)), value: drawn)
                        }
                    }
                }
            }
        }
    }
}
