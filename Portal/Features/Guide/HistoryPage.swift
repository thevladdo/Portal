import SwiftUI

/// The last drive in full light, the others below by day. Swipe or «Modifica» delete.
struct HistoryPage: View {
    let session: LocationSession
    let close: () -> Void
    @Environment(Garage.self) private var garage
    @State private var full = false
    @State private var editing = false
    @State private var selected = Set<TripSummary.ID>()
    @State private var confirmDelete = false
    @State private var path: [TripSummary.ID] = []

    private func number(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1))) }
    private func duration(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds.rounded()).formatted(
            .time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond(padMinuteToLength: 2)))
    }
    private func dashboard(_ item: TripSummary) -> String { item.total.average.map { number(garage.current.displayed($0)) } ?? "—" }

    var body: some View {
        let calendar = portalCalendar()
        let cutoff = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: .now)) ?? .distantPast
        // The latest drive always opens the page, however old; editing puts it back among the others so it can be selected.
        let latest = editing ? nil : session.history.first
        let recent = full || editing ? session.history : session.history.filter { $0.total.start >= cutoff }
        let listed = recent.filter { $0.id != latest?.id }
        let days = Dictionary(grouping: listed) { calendar.startOfDay(for: $0.total.start) }.sorted { $0.key > $1.key }
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    if let latest {
                        Button {
                            path = [latest.id]
                        } label: {
                            hero(latest, day: historyDayTitle(latest.total.start, now: .now, calendar: calendar))
                        }
                        .buttonStyle(PortalPress())
                        .contextMenu { deleteButton(latest) }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) { deleteButton(latest) }
                    } else if session.history.isEmpty {
                        ContentUnavailableView("Ancora nessun viaggio", systemImage: "clock.arrow.circlepath").padding(.top, 120)
                    }
                    ForEach(days, id: \.key) { day, items in
                        Text(historyDayTitle(day, now: .now, calendar: calendar)).font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.portalSoft).accessibilityAddTraits(.isHeader)
                            .padding(.horizontal, 22).padding(.top, 18).padding(.bottom, 6)
                        ForEach(items) { item in
                            Button {
                                if !editing {
                                    path = [item.id]
                                } else if selected.remove(item.id) == nil {
                                    selected.insert(item.id)
                                }
                            } label: {
                                row(item)
                            }
                            .buttonStyle(PortalPress())
                            .accessibilityAddTraits(selected.contains(item.id) ? .isSelected : [])
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) { if !editing { deleteButton(item) } }
                            .padding(.horizontal, 8)
                        }
                    }
                    if recent.count < session.history.count {
                        Button("Mostra tutto lo storico") { withAnimation(.smooth) { full = true } }
                            .buttonStyle(PortalQuietButton()).frame(maxWidth: .infinity).padding(.top, 14)
                    }
                }
                .padding(.bottom, 24)
            }
            .swipeActionsContainer()
            .background(Color.portalGround.ignoresSafeArea()).foregroundStyle(Color.portalInk).tint(.portalInk)
            .navigationTitle("Storico").navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: TripSummary.ID.self) { id in
                if let item = session.history.first(where: { $0.id == id }) { SummaryPage(item: item) }
            }
            .toolbar {
                backButton(close)
                if !session.history.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(editing ? "Fine" : "Modifica") {
                            withAnimation(.smooth) { editing.toggle() }
                            selected = []
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if editing {
                    Button(selected.isEmpty ? "Elimina" : "Elimina (\(selected.count))", role: .destructive) { confirmDelete = true }
                        .buttonStyle(PortalQuietButton(height: 60)).disabled(selected.isEmpty).opacity(selected.isEmpty ? 0.5 : 1)
                        .padding(.bottom, 8)
                }
            }
            .confirmationDialog(
                selected.count == 1 ? "Eliminiamo questo viaggio?" : "Eliminiamo \(selected.count) viaggi?",
                isPresented: $confirmDelete, titleVisibility: .visible
            ) {
                Button("Elimina", role: .destructive) {
                    withAnimation {
                        session.deleteSummaries(selected)
                        editing = false
                    }
                    selected = []
                }
            }
            .swipeBack { if path.isEmpty { close() } }
        }
    }

    private func deleteButton(_ item: TripSummary) -> some View {
        Button("Elimina", systemImage: "trash", role: .destructive) { withAnimation { session.deleteSummaries([item.id]) } }
    }

    private func hero(_ item: TripSummary, day: String) -> some View {
        let calibrated = garage.current.displayLine != nil
        return HeroPanel(light: .blue, height: 278) {
            VStack(alignment: .leading, spacing: 12) {
                Text(
                    "\(day), \(item.total.start.formatted(date: .omitted, time: .shortened)) · \(item.mode == .automatic ? String(localized: "Automatica Tutor") : String(localized: "Manuale"))"
                ).font(.subheadline.weight(.medium)).foregroundStyle(Color.portalSoft)
                PortalFigure(text: dashboard(item), size: 88)
                Text(calibrated ? "media cruscotto · \(item.total.average.map(number) ?? "—") GPS" : "media GPS")
                    .font(.subheadline).foregroundStyle(Color.portalInk.opacity(0.9))
                Spacer(minLength: 12)
                HStack(spacing: 3) {
                    PortalCell(
                        title: "Distanza", value: number(item.total.meters / 1000), unit: "km", size: 20,
                        corners: .portalLeading)
                    PortalCell(title: "Tempo", value: duration(item.total.duration), size: 20, corners: .portalMiddle)
                    PortalCell(title: "Tratte", value: item.routes.count.formatted(), size: 20, corners: .portalTrailing)
                }
                .padding(.horizontal, -8)
            }
            .padding(.horizontal, 24).padding(.top, 24).padding(.bottom, 16)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func row(_ item: TripSummary) -> some View {
        HStack(spacing: 14) {
            if editing {
                Image(systemName: selected.contains(item.id) ? "checkmark.circle.fill" : "circle").font(.system(size: 26))
                    .contentTransition(.symbolEffect(.replace)).animation(.snappy, value: selected.contains(item.id))
                    .frame(width: 46, height: 46).accessibilityHidden(true)
            } else {
                PortalIcon(item.mode == .automatic ? PortalIcon.gantry : "hand.raised")
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.total.start.formatted(date: .omitted, time: .shortened)).font(.callout.weight(.semibold))
                Text(
                    item.routes.isEmpty
                        ? "\(number(item.total.meters / 1000)) km · \(duration(item.total.duration))"
                        : "\(number(item.total.meters / 1000)) km · \(duration(item.total.duration)) · \(item.routes.count) tratte"
                )
                .font(.footnote).foregroundStyle(Color.portalSoft)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 0) {
                Text(verbatim: dashboard(item)).font(.portalNumber(22, weight: .medium))
                if garage.current.displayLine != nil {
                    Text(verbatim: (item.total.average.map(number) ?? "—") + " GPS").font(.footnote).foregroundStyle(Color.portalSoft)
                }
            }
        }
        .lineLimit(1).minimumScaleFactor(0.75)
        .padding(.leading, 14).padding(.trailing, 18).padding(.vertical, 12)
        .background(Color.portalCard, in: .rect(cornerRadius: 26, style: .continuous))
        .contentShape(.rect(cornerRadius: 26))
        .accessibilityElement(children: .combine)
    }
}
