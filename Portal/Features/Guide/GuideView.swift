import ActivityKit
import SwiftUI

struct GuideView: View {
    let session: LocationSession
    let presented: Bool, interactive: Bool
    /// Onboarding and greeting borrow the ring: how much of it is lit before Guida takes over.
    var intro: Double? = nil
    let replay: () -> Void
    let onboarding: () -> Void
    @Environment(Garage.self) private var garage
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduced
    @ScaledMetric(relativeTo: .largeTitle) private var readingSize: CGFloat = 100
    @Environment(\.openURL) private var openURL
    @AppStorage("portal.mode") private var mode = MeasurementMode.automatic
    @State private var settings = false
    @State private var confirmEnd = false
    @State private var summary = false
    @State private var history = false
    @State private var pendingMode: MeasurementMode?
    @State private var permissionHelp = false
    @State private var resetAvailableAt = Date.distantPast
    @State private var resetStart: Date?
    @State private var mark: String?
    @AccessibilityFocusState private var focus: Focus?
    private enum Focus { case heading, value }
    private struct Lap: Equatable { let start: Date?, resets: Int }
    private var demo: Bool {
        #if DEBUG
            session.isDemo
        #else
            false
        #endif
    }
    // The demo borrows a typical calibration (+5 % and 2 km/h) so the dashboard-scale screens can be seen without points.
    private var displayLine: (slope: Double, offset: Double)? { garage.current.displayLine ?? (demo ? (1.05, 2.0) : nil) }
    private func shown(_ speed: Double) -> Double {
        guard let line = displayLine, speed >= 1 else { return speed }
        return line.slope * speed + line.offset
    }
    private func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)))
    }
    private func duration(_ seconds: TimeInterval) -> String {
        let n = Int(max(0, seconds))
        return n >= 3600 ? String(format: "%d:%02d:%02d", n / 3600, n / 60 % 60, n % 60) : String(format: "%02d:%02d", n / 60, n % 60)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: session.trip == nil || !interactive ? 86400 : 1)) { context in
            let now = max(context.date, session.trip?.intervalStart ?? context.date)
            let interval = displayedInterval(at: now)
            let fresh = session.trip.map { !stale($0, at: now) } ?? false
            let warningAverage = session.trip?.route != nil ? session.trip?.route?.average : interval?.average
            let above = fresh && (warningAverage ?? 0) > 130
            VStack(spacing: 0) {
                GeometryReader { available in
                    ScrollView {
                        VStack(spacing: 0) {
                            header(above: above).reveal(0, presented, reduced)
                            ZStack {
                                Color.clear.frame(height: 44); notice
                            }.padding(.top, 28).reveal(0, presented, reduced)
                            Spacer(minLength: 12)
                            gauge(at: now, width: min(304, available.size.width - 48, max(190, available.size.height - 330)))
                            caption(at: now).font(.body.weight(.medium)).foregroundStyle(Color.portalSoft)
                                .multilineTextAlignment(.center).padding(.horizontal, 20).padding(.top, 24)
                                .frame(minHeight: 68, alignment: .top)
                                .reveal(1, presented, reduced)
                            Spacer(minLength: 16)
                            // Always laid out, so the ring never moves when a measurement starts or ends.
                            cells(interval).accessibilityHidden(session.trip == nil)
                        }
                        .padding(.horizontal, 16).padding(.bottom, 16)
                        .frame(minHeight: available.size.height)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .background(alignment: .bottom) {
                        LightField(
                            light: intro == nil ? light(above: above, at: now) : .blue,
                            height: available.size.height + available.safeAreaInsets.top,
                            moving: !settings && !history && !summary
                        )
                        .animation(
                            reduced ? .easeInOut(duration: 0.2) : .portalArrive(1.3),
                            value: intro == nil ? light(above: above, at: now) : .blue
                        )
                        .background(Color.portalPanel)
                        .clipShape(.rect(bottomLeadingRadius: 46, bottomTrailingRadius: 46, style: .continuous))
                        .ignoresSafeArea(edges: .top)
                    }
                }
                controls.padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 6).reveal(4, presented, reduced)
            }
        }
        .foregroundStyle(Color.portalInk)
        // A page pushes Guida back; the summary is what the camera finds going through it.
        .scaleEffect(reduced ? 1 : summary ? 1.08 : settings || history ? 0.92 : 1)
        .offset(x: !reduced && (settings || history) ? -56 : 0).opacity(settings || history ? 0.45 : 1)
        .background(Color(UIColor.systemBackground).ignoresSafeArea())
        .accessibilityHidden(settings || history || summary)
        .allowsHitTesting(!settings && !history && !summary)
        .task(id: demo && interactive) {
            #if DEBUG
                guard demo && interactive else { return }
                do {
                    while !Task.isCancelled {
                        session.updateDemo(at: .now)
                        try await Task.sleep(for: .seconds(1))
                    }
                } catch {}
            #endif
        }
        .onChange(of: interactive) { _, active in
            if active {
                focus = session.trip == nil ? .heading : .value
            } else {
                settings = false; history = false; pendingMode = nil; confirmEnd = false; summary = false; permissionHelp = false
            }
        }
        // One lap of light around the ring when a measurement starts and at every Reset.
        .task(id: Lap(start: session.trip?.start, resets: session.resetCount)) {
            // A drive closed mid-lap must not leave its dots lit.
            guard session.trip != nil else { resetStart = nil; return }
            resetStart = .now
            do {
                try await Task.sleep(for: .milliseconds(reduced ? 260 : 930))
                resetStart = nil
            } catch {}
        }
        .sensoryFeedback(.success, trigger: session.resetCount)
        .alert(mark ?? "", isPresented: Binding(get: { mark != nil }, set: { if !$0 { mark = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Puoi farlo anche a voce: di’ a Siri «Segna un portale con Portal».")
        }
        .confirmationDialog("Chiudiamo la misura?", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("Termina", role: .destructive) {
                session.finish(); withAnimation(.portalCamera) { summary = session.lastSummary != nil }
            }
            Button("Continua a misurare", role: .cancel) {}
        }
        .overlay {
            if history {
                HistoryPage(session: session) { withAnimation(.portalCamera) { history = false } }.transition(.move(edge: .trailing))
            } else if summary, let item = session.lastSummary {
                NavigationStack {
                    SummaryPage(item: item).toolbar { backButton { withAnimation(.portalCamera) { summary = false } } }
                        .swipeBack { withAnimation(.portalCamera) { summary = false } }
                }.transition(FocusPull())
            } else if settings {
                PortalSettings(
                    session: session, close: { toggleSettings(false) },
                    onboarding: {
                        settings = false; onboarding()
                    },
                    demo: {
                        settings = false; replay()
                    }
                )
                .transition(.move(edge: .trailing))
            }
        }
        .onChange(of: session.canMeasure) { _, allowed in
            if allowed, let pendingMode { startMeasure(pendingMode) }
        }
        .onChange(of: session.permission) { _, permission in
            if permission == .denied || permission == .restricted { pendingMode = nil }
        }
        .onChange(of: session.trip?.start) { _, value in if value != nil { pendingMode = nil } }
        .alert("Posizione non attiva", isPresented: $permissionHelp) {
            Button("Apri Impostazioni") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
            Button("Più tardi", role: .cancel) {}
        } message: {
            Text("Senza la posizione precisa non riusciamo a misurare. Attivala dalle impostazioni dell’iPhone.")
        }
    }

    // The section being driven is the title; the road moves to the line above it.
    private var heading: (above: String, title: String) {
        guard let trip = session.trip else {
            return (
                session.awaitingCarPermission
                    ? String(localized: "CarPlay · serve la posizione precisa") : String(localized: "Pronti quando vuoi"),
                String(localized: "Guida")
            )
        }
        if demo { return (String(localized: "Tratta simulata"), String(localized: "Tutor · A1 verso Bologna · Demo")) }
        if let route = trip.route {
            let title = route.title ?? String(localized: "Tratta manuale")
            if let road = route.section?.road, !road.isEmpty, title.hasPrefix(road + " · ") {
                return (String(localized: "In tratta · \(road)"), String(title.dropFirst(road.count + 3)))
            }
            return (String(localized: "In tratta"), title)
        }
        return trip.mode == .automatic
            ? (String(localized: "Automatica Tutor"), String(localized: "Cerchiamo i portali Tutor"))
            : (
                String(localized: "Manuale"),
                trip.partial ? String(localized: "GPS attivo · percorso parziale") : String(localized: "Segnale GPS attivo")
            )
    }
    private func header(above: Bool) -> some View {
        let heading = heading
        return HStack(spacing: 10) {
            round("clock.arrow.circlepath", "Storico dei viaggi") { withAnimation(.portalCamera) { history = true } }
            VStack(spacing: 2) {
                // Above 130 the line over the title says why the light turned red.
                Text(
                    !above
                        ? heading.above
                        : session.trip?.route == nil
                            ? String(localized: "Media oltre 130 km/h") : String(localized: "Media di tratta oltre 130 km/h")
                )
                .font(.footnote.weight(above ? .semibold : .medium)).foregroundStyle(above ? Color.portalLimit : .portalSoft)
                Text(heading.title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($focus, equals: .heading)
            }
            .lineLimit(1).minimumScaleFactor(0.65).frame(maxWidth: .infinity)
            round("slider.horizontal.3", "Impostazioni") { toggleSettings(true) }
        }
        .frame(minHeight: 48)
    }
    private func round(_ icon: String, _ label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 18, weight: .medium)).frame(width: 48, height: 48).contentShape(.circle)
        }
        .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle).accessibilityLabel(label)
    }

    /// Between the title and the ring: the mode while idle.
    @ViewBuilder private var notice: some View {
        if session.trip == nil {
            HStack(spacing: 6) {
                modeButton(.manual, "Manuale")
                modeButton(.automatic, "Automatica Tutor")
            }
        } else if !ActivityAuthorizationInfo().areActivitiesEnabled {
            Text("Live Activity spente: su CarPlay il widget non c’è").font(.footnote.weight(.medium)).foregroundStyle(Color.portalLimit)
                .multilineTextAlignment(.center)
        }
    }
    private func modeButton(_ value: MeasurementMode, _ title: LocalizedStringKey) -> some View {
        let selected = mode == value
        return Button {
            withAnimation(.snappy(duration: 0.28)) { mode = value }
        } label: {
            Text(title).font(.body.weight(selected ? .semibold : .medium)).lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(selected ? Color.portalInk : .portalSoft)
                .padding(.horizontal, 18).frame(minHeight: 44).contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(selected ? .regular.interactive() : .identity, in: .capsule)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
    private func light(above: Bool, at date: Date) -> PortalLight {
        guard let trip = session.trip else { return .idle }
        if above { return .red }
        if estimate(at: date) != nil { return .tunnel }
        // Between sections the light stays blue but lower, so entering one is visible at a glance.
        return trip.route != nil || trip.mode == .manual ? .blue : .calm
    }

    private func stale(_ trip: Trip, at date: Date) -> Bool {
        !demo && (trip.interrupted || trip.lastFix.map { date.timeIntervalSince($0) > 15 } == true)
    }
    /// Under the ring: what the chosen mode does, then the current speed or the reason it is missing.
    @ViewBuilder private func caption(at date: Date) -> some View {
        if let trip = session.trip {
            if !demo && !session.canMeasure {
                Label(session.authorized ? "Posizione approssimativa" : "Posizione non attiva", systemImage: "location.slash")
            } else if trip.parked == true {
                Text("Partiamo sopra i 10 km/h")
            } else if session.restored {
                Text("Misura ripresa · aspettiamo il GPS")
            } else if estimate(at: date) != nil, let speed = session.lastSpeed {
                Text("Senza GPS · stima a \(Int(shown(speed * 3.6).rounded())) km/h")
            } else if stale(trip, at: date) {
                Text("Segnale GPS debole · ultimo dato \(trip.lastFix?.formatted(date: .omitted, time: .standard) ?? "—")")
            } else if trip.lastFix == nil {
                Text("Cerchiamo il segnale GPS")
            } else if session.markedEntry != nil {
                Text("Ingresso segnato · ora manca l’uscita")
            } else if let live = session.current, date.timeIntervalSince(live.time) <= 5 {
                Text("adesso \(Int(shown(live.speed).rounded())) km/h").monospacedDigit()
                    .accessibilityLabel("Velocità attuale \(Int(shown(live.speed).rounded())) chilometri orari")
            } else {
                Text(verbatim: " ").accessibilityHidden(true)
            }
        } else {
            VStack(spacing: 8) {
                Text(
                    mode == .automatic
                        ? "All’ingresso e all’uscita delle tratte pensiamo noi. Altrove c’è la media GPS, con Reset."
                        : "Passi sotto un portale? Premi Reset e la media riparte da lì."
                ).font(.callout)
                if !session.canMeasure { Text("Per partire ci serve la posizione precisa.").font(.footnote) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Metres probably driven since the last fix while GPS is missing (a tunnel); nil when GPS is fresh.
    private func estimate(at date: Date) -> Double? {
        demo ? nil : session.trip?.estimatedMeters(at: date, speed: session.lastSpeed)
    }
    private func displayedInterval(at date: Date) -> IntervalResult? {
        guard let trip = session.trip, trip.parked != true else { return nil }
        // In a tunnel the average continues at the last speed instead of freezing.
        if let extra = estimate(at: date) {
            if let route = trip.route, trip.intervalStart <= route.start {
                return IntervalResult(
                    start: route.start, end: date, meters: max(0, trip.totalMeters - route.initialMeters) + extra, measured: true)
            }
            return IntervalResult(start: trip.intervalStart, end: date, meters: trip.intervalMeters + extra, measured: true)
        }
        let end = stale(trip, at: date) ? max(trip.lastFix ?? trip.intervalStart, trip.intervalStart) : date
        if let route = trip.route, trip.intervalStart <= route.start {
            return IntervalResult(
                start: route.start, end: route.sampleTime ?? end, meters: max(0, trip.totalMeters - route.initialMeters),
                measured: route.average != nil)
        }
        return trip.interval(at: end)
    }

    private func gauge(at date: Date, width: CGFloat) -> some View {
        let interval = displayedInterval(at: date)
        let reset =
            !(session.trip?.intervals.isEmpty ?? true)
            && (session.trip?.intervalStart ?? .distantPast) > (session.trip?.route?.start ?? .distantPast)
        // Calibrated: the numbers read like the dashboard; the 130 warning still follows the real GPS average.
        // Whole sentences per scale: word order differs between languages.
        let dashboard = displayLine != nil
        let label =
            reset
            ? (dashboard ? String(localized: "Media cruscotto dal Reset") : String(localized: "Media GPS dal Reset"))
            : demo
                ? (dashboard
                    ? String(localized: "Media cruscotto da ingresso stimato") : String(localized: "Media GPS da ingresso stimato"))
                : session.trip?.route != nil
                    ? (dashboard ? String(localized: "Media cruscotto di tratta") : String(localized: "Media GPS di tratta"))
                    : session.trip != nil
                        ? (dashboard ? String(localized: "Media cruscotto della sessione") : String(localized: "Media GPS della sessione"))
                        : (dashboard ? String(localized: "Velocità media cruscotto") : String(localized: "Velocità media GPS"))
        let estimating = estimate(at: date) != nil
        let value = reset && (interval?.duration ?? 0) < 1 ? number(0) : interval?.average.map { number(shown($0)) } ?? "—"
        // The section total after a Reset follows the same estimate as the big number.
        let total = session.trip.flatMap { trip -> Double? in
            guard let route = trip.route, let extra = estimate(at: date) else { return trip.route?.average }
            return max(0, trip.totalMeters - route.initialMeters + extra) * 3.6 / max(1, date.timeIntervalSince(route.start))
        }
        let idle = session.trip == nil
        let size = min(readingSize, width * 0.33)
        return ZStack {
            if !type.isAccessibilitySize {
                if let intro {
                    DotRing(progress: intro)
                } else if let resetStart, !reduced {
                    TimelineView(.animation) { frame in
                        let t = min(1, max(0, frame.date.timeIntervalSince(resetStart) / 0.92))
                        DotRing(progress: progress(at: date), hollow: estimating, sweep: t * t * (3 - 2 * t))
                    }
                } else {
                    DotRing(progress: progress(at: date), hollow: estimating).animation(reduced ? nil : .linear(duration: 1), value: date)
                }
                if intro == nil, let route = session.trip?.route, !reduced { EntryPulse().id(route.id) }
            }
            VStack(spacing: 14) {
                if !idle {
                    Text(label + (estimating ? "\n" + String(localized: "stima") : "")).font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.portalSoft).multilineTextAlignment(.center).frame(maxWidth: 200)
                }
                // The digits roll at a Reset, never while they tick.
                PortalFigure(text: idle ? idleFigure : value, size: size).contentTransition(.numericText())
                    .animation(reduced ? nil : .portalArrive(0.9), value: session.resetCount)
                if idle {
                    Text(mode == .automatic ? "tratte riconoscibili" : "media dal Reset").font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.portalSoft)
                }
                // After a Reset inside a section the big number is the Reset average; the section total stays in view below it.
                if session.trip?.route != nil, let average = total, reset {
                    VStack(spacing: 0) {
                        Text("totale").font(.footnote.weight(.medium)).foregroundStyle(Color.portalSoft)
                        Text(verbatim: number(shown(average))).font(.portalNumber(27))
                    }
                    .accessibilityElement(children: .ignore).accessibilityAddTraits(.isStaticText)
                    .accessibilityLabel("Media di tratta finora \(number(shown(average))) chilometri orari")
                }
            }
            .padding(.horizontal, type.isAccessibilitySize ? 8 : 24)
            .accessibilityElement(children: reset ? .contain : .ignore)
            .accessibilityLabel(
                idle
                    ? Text(mode == .automatic ? "\(session.catalog.active.routes.count) tratte" : "Manuale")
                    : Text(
                        estimating
                            ? String(localized: "\(label), stima, \(value) chilometri orari")
                            : String(localized: "\(label), \(value) chilometri orari"))
            )
            .accessibilityFocused($focus, equals: .value)
            .reveal(1, presented, reduced)
        }
        .frame(width: type.isAccessibilitySize ? nil : width, height: type.isAccessibilitySize ? nil : width)
        .anchorPreference(key: RingBounds.self, value: .bounds) { $0 }
        .frame(maxWidth: .infinity)
    }
    private var idleFigure: String {
        mode == .automatic ? (presented ? session.catalog.active.routes.count : 0).formatted() : number(0)
    }
    private func progress(at date: Date) -> Double? { session.trip?.sectionProgress(extra: estimate(at: date) ?? 0) }

    private func cells(_ interval: IntervalResult?) -> some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 3)) : AnyLayout(HStackLayout(spacing: 3))
        return layout {
            PortalCell(
                title: "Distanza", value: interval.map { number($0.meters / 1000) } ?? "—", unit: interval == nil ? "" : "km",
                corners: .portalLeading
            ).reveal(2, presented && session.trip != nil, reduced)
            PortalCell(title: "Tempo", value: interval.map { duration($0.duration) } ?? "—", corners: .portalTrailing)
                .reveal(3, presented && session.trip != nil, reduced)
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            if session.trip != nil {
                Button("Termina") { confirmEnd = true }.buttonStyle(PortalQuietButton(height: 72, wide: true)).frame(width: 104)
                    .transition(.scale(scale: 0.5, anchor: .trailing).combined(with: .opacity))
            }
            Button {
                if session.trip != nil {
                    if Date.now >= resetAvailableAt { session.reset() }
                } else {
                    requestStart()
                }
            } label: {
                if session.trip == nil {
                    Text("Avvia misura")
                } else {
                    Label {
                        Text("Reset")
                    } icon: {
                        // One full turn back at every Reset.
                        Image(systemName: "arrow.counterclockwise").rotationEffect(
                            .degrees(reduced ? 0 : -360 * Double(session.resetCount))
                        )
                        .animation(.portalArrive(0.9), value: session.resetCount)
                    }
                }
            }
            .buttonStyle(PortalPrimaryButton(height: 72))
            .disabled(session.trip?.parked == true)
            if session.trip != nil && !demo {
                Button {
                    mark = session.markGate()
                } label: {
                    Image(systemName: session.markedEntry == nil ? "mappin" : "flag.checkered").font(.system(size: 20, weight: .medium))
                        .contentTransition(.symbolEffect(.replace)).animation(.snappy, value: session.markedEntry == nil)
                        .frame(width: 72, height: 72).background(Color.portalQuiet, in: .circle).contentShape(.circle)
                }
                .buttonStyle(PortalPress())
                .accessibilityLabel(session.markedEntry == nil ? "Segna portale di ingresso" : "Segna portale di uscita")
                .transition(.scale(scale: 0.5, anchor: .leading).combined(with: .opacity))
            }
        }
        .animation(reduced ? .easeOut(duration: 0.2) : .spring(duration: 0.55, bounce: 0.22), value: session.trip == nil)
    }

    private func toggleSettings(_ visible: Bool) {
        withAnimation(.portalCamera) { settings = visible }
    }

    private func requestStart() {
        if session.canMeasure {
            startMeasure(mode)
        } else if session.permission == .denied || session.permission == .restricted {
            permissionHelp = true
        } else {
            pendingMode = mode
            session.requestPermission()
        }
    }
    private func startMeasure(_ mode: MeasurementMode) {
        resetAvailableAt = Date.now.addingTimeInterval(0.35)
        session.start(mode)
    }
}

private extension View {
    func reveal(_ index: Int, _ visible: Bool, _ reduced: Bool) -> some View {
        // A waterfall: each element travels less than the one before and starts sooner after it.
        let step = Double(index)
        return opacity(visible ? 1 : 0).blur(radius: reduced || visible ? 0 : 10).offset(y: reduced || visible ? 0 : 34 - 5 * step)
            .animation(reduced ? .easeOut(duration: 0.2) : .portalArrive(0.85).delay(step * (0.11 - 0.01 * step)), value: visible)
    }
}

/// The ring answers the entry gantry with one expanding wave of dots.
private struct EntryPulse: View {
    @State private var passed = false
    var body: some View {
        DotRing(dim: 1).scaleEffect(passed ? 1.28 : 1).opacity(passed ? 0 : 0.9)
            .allowsHitTesting(false).accessibilityHidden(true)
            .onAppear { withAnimation(.easeOut(duration: 1.4)) { passed = true } }
    }
}
