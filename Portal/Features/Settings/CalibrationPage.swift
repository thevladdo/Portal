import SwiftUI

struct CalibrationPage: View {
    let session: LocationSession
    @Environment(Garage.self) private var garage
    @Environment(\.openURL) private var openURL
    @State private var dashboard = ""
    @State private var restarting = false
    /// A reading too far from the GPS to be saved without asking.
    @State private var odd: CalibrationPoint?
    @FocusState private var editing: Bool
    private func number(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1))) }
    /// Whole km/h, decimals dropped: a dashboard shows no decimals, and a figure that changes every second can't be matched to it.
    private func gps(at date: Date) -> Double? {
        session.speeds.average(at: date).map { $0.rounded(.down) }.flatMap { $0 >= 1 ? $0 : nil }
    }
    var body: some View {
        let points = garage.current.fitted
        let line = garage.current.calibration
        HeroPage(light: .blue, height: 358) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(spacing: 16) {
                    CalibrationChart(points: points, line: line).frame(height: 226)
                    HStack(spacing: 3) {
                        let gps = gps(at: context.date)
                        PortalCell(
                            title: "GPS · media 5 s", value: gps.map { $0.formatted() } ?? String(localized: "In attesa"),
                            size: gps == nil ? 20 : 30,
                            corners: .portalLeading, stretch: true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Cruscotto in km/h").font(.footnote.weight(.medium)).opacity(0.7).lineLimit(1).minimumScaleFactor(0.7)
                                .accessibilityHidden(true)
                            TextField("Cruscotto in km/h", text: $dashboard, prompt: Text(verbatim: "—").foregroundStyle(.gray))
                                .font(.portalNumber(30, weight: .medium)).keyboardType(.decimalPad).focused($editing).tint(
                                    Color(hex: 0x1F52CF)
                                )
                                .accessibilityLabel("Cruscotto in km/h")
                        }
                        .foregroundStyle(Color(hex: 0x070A12)).padding(.horizontal, 18).padding(.vertical, 14)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .background(.white.opacity(0.94), in: .rect(cornerRadii: .portalTrailing, style: .continuous))
                        .contentShape(.rect).onTapGesture { editing = true }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 16)
            }
        } content: {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let gps = gps(at: context.date)
                // Read even without a speed: skipped by a short circuit, a number typed while waiting would never enable the button.
                let typed = dashboardValue
                VStack(alignment: .leading, spacing: 10) {
                    Button("Salva punto") {
                        guard let current = self.gps(at: .now), let value = dashboardValue else { return }
                        if Vehicle.plausible(gps: current, dashboard: value) {
                            save(gps: current, dashboard: value)
                        } else {
                            editing = false
                            odd = CalibrationPoint(gps: current, dashboard: value)
                        }
                    }
                    .buttonStyle(PortalPrimaryButton()).disabled(gps == nil || typed == nil || points.count >= Vehicle.maxPoints)
                    .padding(.horizontal, 8)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Scrivi la velocità che segna il cruscotto e tocca Salva punto. Se guidi tu, ci pensa il passeggero.")
                        if points.count >= Vehicle.maxPoints {
                            Text("Con \(Vehicle.maxPoints) punti siamo al completo. Togline uno, oppure ricomincia da capo.")
                        } else if gps == nil {
                            Text("Aspettiamo la velocità dal GPS: devi essere in movimento.")
                        }
                    }
                    .font(.footnote).foregroundStyle(Color.portalSoft).padding(.horizontal, 20)
                }
            }
            .padding(.top, 5).padding(.bottom, 12)
            if !session.canMeasure {
                Button("Attiva la posizione precisa") {
                    if session.permission == .denied || session.permission == .restricted {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    } else {
                        session.requestPermission()
                    }
                }
                .buttonStyle(PortalQuietButton()).frame(maxWidth: .infinity).padding(.bottom, 12)
            }
            if line != nil {
                HStack(spacing: 3) {
                    real(50, .init(topLeading: 30, bottomLeading: 10, bottomTrailing: 10, topTrailing: 10))
                    real(90, .portalMiddle)
                    real(130, .init(topLeading: 10, bottomLeading: 10, bottomTrailing: 10, topTrailing: 30))
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Punti salvati").font(.headline).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text(verbatim: "\(points.count)/\(Vehicle.maxPoints)").font(.subheadline).foregroundStyle(Color.portalSoft)
                        .contentTransition(.numericText())
                }.padding(.trailing, 12).padding(.bottom, 4)
                ForEach(points.sorted { $0.gps < $1.gps }) { point in
                    HStack(spacing: 10) {
                        Text(
                            "GPS \(point.gps.formatted(.number.precision(.fractionLength(0...1)))) → cruscotto \(point.dashboard.formatted(.number)) km/h"
                        ).font(.callout)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Spacer(minLength: 0)
                        Text((point.dashboard / point.gps - 1).formatted(.percent.precision(.fractionLength(1)).sign(strategy: .always())))
                            .font(.subheadline).foregroundStyle(Color.portalSoft)
                        Button {
                            var v = garage.current; v.points.removeAll { $0.id == point.id }
                            withAnimation(.portalArrive(0.9)) { garage.save(v) }
                        } label: {
                            Image(systemName: "minus").frame(width: 44, height: 44).contentShape(.rect)
                        }
                        .buttonStyle(PortalPress()).accessibilityLabel("Rimuovi punto")
                    }.frame(minHeight: 50)
                }
                if points != garage.current.points {
                    Text("Hai cambiato gomme: i punti di prima li abbiamo adattati alla misura di adesso.")
                        .font(.footnote).foregroundStyle(Color.portalSoft).padding(.trailing, 12).padding(.bottom, 10)
                }
                if points.isEmpty {
                    Text(
                        "Con almeno un punto, Guida e CarPlay segnano come il tuo cruscotto. L’avviso oltre 130 resta sulla media GPS reale."
                    )
                    .font(.footnote).foregroundStyle(Color.portalSoft).padding(.trailing, 12).padding(.bottom, 10)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 20).padding(.trailing, 8).padding(.top, 20).padding(
                .bottom, 10
            )
            .portalCard(
                line == nil
                    ? .init(topLeading: 30, bottomLeading: 30, bottomTrailing: 30, topTrailing: 30)
                    : .init(topLeading: 10, bottomLeading: 30, bottomTrailing: 30, topTrailing: 10))
            if let line {
                settingsGroup {
                    Toggle(
                        isOn: Binding(
                            get: { garage.current.showEstimate },
                            set: { flag in
                                var v = garage.current; v.showEstimate = flag; garage.save(v)
                            })
                    ) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Mostra i valori del cruscotto").font(.body.weight(.medium))
                            Text(
                                verbatim:
                                    "GPS × \(line.slope.formatted(.number.precision(.fractionLength(3)))) + \(number(line.offset)) km/h"
                            ).font(.footnote).foregroundStyle(Color.portalSoft)
                        }
                    }
                    if let gps = session.current?.speed, let shown = garage.current.dashboard(atGPS: gps) {
                        LabeledContent(
                            "Ora", value: String(localized: "GPS \(Int(gps.rounded())) → cruscotto \(Int(shown.rounded())) km/h")
                        ).font(.footnote)
                    }
                    Text(
                        "Più punti salvi, a velocità diverse, più la stima è precisa. Vale da 10 a 180 km/h."
                    ).font(.footnote).foregroundStyle(Color.portalSoft)
                }
                Button("Ripristina calibrazione predefinita", role: .destructive) { restarting = true }
                    .buttonStyle(PortalQuietButton(plain: true)).frame(maxWidth: .infinity).padding(.top, 8)
            }
        }
        .toggleStyle(PortalToggleStyle())
        .sensoryFeedback(.impact(weight: .light), trigger: points.count)
        .navigationTitle("Calibrazione")
        .onAppear { session.calibrate(true) }.onDisappear { session.calibrate(false) }
        .alert("Qualcosa non torna", isPresented: Binding(get: { odd != nil }, set: { if !$0 { odd = nil } }), presenting: odd) { point in
            Button("Ricontrollo", role: .cancel) {}
            Button("Salva lo stesso") { save(gps: point.gps, dashboard: point.dashboard) }
        } message: { point in
            Text(
                "Cruscotto \(point.dashboard.formatted(.number)), GPS \(point.gps.formatted()) km/h. Di solito il cruscotto segna appena più del GPS, e un punto sbagliato sposta tutta la calibrazione."
            )
        }
        .confirmationDialog(
            "Cancelliamo tutti i punti e torniamo alle velocità del GPS?", isPresented: $restarting, titleVisibility: .visible
        ) {
            Button("Ripristina", role: .destructive) {
                var v = garage.current; v.points.removeAll()
                withAnimation(.portalArrive(0.9)) { garage.save(v) }
            }
        }
    }
    private func save(gps: Double, dashboard value: Double) {
        var vehicle = garage.current
        guard vehicle.add(gps: gps, dashboard: value) else { return }
        withAnimation(.portalArrive(0.9)) { garage.save(vehicle) }
        dashboard = ""; editing = false
    }
    private var dashboardValue: Double? {
        guard let value = Double(dashboard.replacingOccurrences(of: ",", with: ".")), (1...350).contains(value) else { return nil }
        return value
    }
    private func real(_ speed: Double, _ corners: RectangleCornerRadii) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("A \(Int(speed)) reali").font(.footnote).foregroundStyle(Color.portalSoft).lineLimit(1).minimumScaleFactor(0.7)
            Text(verbatim: garage.current.dashboard(atGPS: speed).map { Int($0.rounded()).formatted() } ?? "—")
                .font(.portalNumber(30, weight: .medium)).contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).padding(.vertical, 16).portalCard(corners)
        .accessibilityElement(children: .combine)
    }
}

/// Dashboard against GPS: the fitted line over the dashed one of true speed.
private struct CalibrationChart: View {
    let points: [CalibrationPoint]
    let line: (slope: Double, offset: Double)?
    @State private var opened = false
    var body: some View {
        // 30–150 km/h by default, wider when a point falls outside.
        let low = min(30, (points.map(\.gps).min() ?? 30) - 10), high = max(150, (points.map(\.gps).max() ?? 150) + 10)
        let top = max(high, points.map(\.dashboard).max() ?? high, line.map { $0.slope * high + $0.offset } ?? high)
        GeometryReader { geo in
            let place = { (gps: Double, dashboard: Double) in
                CGPoint(
                    x: 12 + (geo.size.width - 24) * (gps - low) / (high - low),
                    y: geo.size.height - 12 - (geo.size.height - 24) * (dashboard - low) / (top - low))
            }
            ZStack(alignment: .topLeading) {
                Segment(from: place(low, low), to: place(high, high))
                    .stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: [1, 6])).opacity(0.45)
                // A pen traces the line; a new point bends it.
                if let line {
                    Drawn { drawn in
                        Segment(from: place(low, line.slope * low + line.offset), to: place(high, line.slope * high + line.offset))
                            .trim(to: drawn ? 1 : 0).stroke(style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                            .animation(.portalCamera.speed(0.6).delay(0.25), value: drawn)
                    }
                }
                ForEach(points) { point in
                    // On opening the points appear as the pen reaches them; a point just saved lands at once.
                    CalibrationDot(
                        value: point.dashboard, latest: point.id == points.last?.id,
                        delay: opened ? 0 : 0.4 + 0.5 * (point.gps - low) / (high - low)
                    )
                    .position(place(point.gps, point.dashboard))
                }
                Text("tratteggio: velocità reale").font(.caption).opacity(0.85)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(.trailing, 8)
            }
        }
        .foregroundStyle(Color.portalInk)
        .onAppear { opened = true }
        .accessibilityElement(children: .ignore).accessibilityLabel("Punti salvati · \(points.count)/\(Vehicle.maxPoints)")
    }
}

/// A saved point: it lands on the chart, and the newest one sends out a ripple.
private struct CalibrationDot: View {
    let value: Double
    let latest: Bool
    @State var delay: Double
    var body: some View {
        Drawn { drawn in
            Circle().frame(width: latest ? 14 : 10, height: latest ? 14 : 10)
                .background {
                    if latest {
                        Circle().stroke(lineWidth: 1.5).scaleEffect(drawn ? 3.6 : 0.5).opacity(drawn ? 0 : 0.9)
                            .animation(.easeOut(duration: 1.1).delay(delay + 0.12), value: drawn)
                    }
                }
                .scaleEffect(drawn ? 1 : 0)
                .animation(.spring(duration: 0.5, bounce: 0.4).delay(delay), value: drawn)
                .overlay {
                    Text(verbatim: value.formatted(.number)).font(.footnote.weight(.semibold)).fixedSize()
                        .offset(x: -24, y: drawn ? -13 : -5).opacity(drawn ? 1 : 0)
                        .animation(.portalArrive(0.6).delay(delay + 0.1), value: drawn)
                }
        }
    }
}
