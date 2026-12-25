import SwiftUI

struct CatalogPage: View {
    let catalog: CatalogStore
    var body: some View {
        let current = catalog.current
        let active = catalog.active
        HeroPage(height: 240) {
            VStack(alignment: .leading, spacing: 12) {
                Drawn { drawn in
                    PortalFigure(text: (drawn ? active.routes.count : 0).formatted(), size: 104).contentTransition(.numericText())
                        .animation(.portalArrive(1.1), value: drawn ? active.routes.count : 0)
                }
                Text(
                    catalog.unconfirmed > 0
                        ? "tratte che riconosciamo dal GPS, \(catalog.unconfirmed) ancora da confermare"
                        : "tratte che riconosciamo dal GPS"
                ).font(.callout).frame(maxWidth: 310, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 24).padding(.top, 16).padding(.bottom, 40)
            .accessibilityElement(children: .ignore).accessibilityAddTraits(.isStaticText)
            .accessibilityLabel("\(active.routes.count) tratte").accessibilityIdentifier("recognisedRoutes")
        } content: {
            settingsGroup {
                Text("Quante ne riconosciamo").font(.headline).accessibilityAddTraits(.isHeader)
                let systems = ["Tutor", "SICVe", "Vergilius", "Altri"]
                ForEach(systems, id: \.self) { system in
                    SystemRow(
                        delay: 0.25 + 0.09 * Double(systems.firstIndex(of: system) ?? 0),
                        name: system == "Altri" ? String(localized: "Altri a media") : system,
                        recognised: current.recognised[system] ?? 0, census: current.census[system] ?? 0)
                }
                Text(
                    "Delle altre non sappiamo dove sono i portali. Finché non le segni, lì la misura automatica non parte."
                ).font(.footnote).foregroundStyle(Color.portalSoft)
            }
            settingsGroup {
                HStack {
                    Text("Segnate da te").font(.headline).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text(verbatim: catalog.learned.count.formatted()).font(.subheadline).foregroundStyle(Color.portalSoft)
                }
                ForEach(catalog.learned, id: \.id) { section in
                    HStack(spacing: 14) {
                        PortalIcon("mappin")
                        Text(section.name).font(.callout.weight(.medium))
                        Spacer(minLength: 0)
                        Button {
                            withAnimation { try? catalog.forget(section.id) }
                        } label: {
                            Image(systemName: "minus").frame(width: 44, height: 44).contentShape(.rect)
                        }.buttonStyle(PortalPress()).accessibilityLabel("Elimina tratta segnata")
                    }
                }
                Text(
                    "Ne manca una? Durante una misura tocca il segnaposto in Guida sotto l’ingresso e sotto l’uscita, o di’ a Siri «Segna un portale con Portal»."
                )
                .font(.footnote).foregroundStyle(Color.portalSoft)
                if catalog.redundant > 0 {
                    Text("\(catalog.redundant) sono diventate ufficiali, quindi teniamo in pausa le tue.").font(.footnote)
                        .foregroundStyle(Color.portalSoft)
                }
            }
            settingsGroup {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Ultimo aggiornamento").font(.body.weight(.medium))
                        Text(
                            current.updated == .distantPast
                                ? "—" : current.updated.formatted(date: .abbreviated, time: .shortened)
                        ).font(.footnote).foregroundStyle(Color.portalSoft)
                        Text("Versione \(current.version)").font(.footnote).foregroundStyle(Color.portalSoft)
                    }
                    Spacer(minLength: 0)
                    Button {
                        Task { await catalog.refresh() }
                    } label: {
                        if catalog.checking {
                            ProgressView().tint(.portalOnSolid)
                        } else {
                            Text(catalog.failure == nil ? "Controlla" : "Riprova")
                        }
                    }
                    .buttonStyle(PortalPrimaryButton(height: 48)).fixedSize().disabled(catalog.checking)
                    .accessibilityLabel(
                        catalog.checking ? "Stiamo controllando" : catalog.failure == nil ? "Controlla aggiornamenti" : "Riprova")
                }
                if let failure = catalog.failure, !catalog.checking {
                    Label(failure, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Color.portalLimit)
                }
            }
            settingsGroup {
                Text(
                    "Strade: \(current.roads.joined(separator: ", ")). Dove il Ministero non segna dispositivi a velocità media, come sulla A24, non ci sono tratte."
                )
                Text(
                    "Fonti: Ministero delle Infrastrutture e dei Trasporti (velox.mit.gov.it), OpenStreetMap (© OpenStreetMap contributors, licenza ODbL) e Ministero delle Imprese e del Made in Italy (IODL 2.0)."
                )
            }
            .font(.footnote).foregroundStyle(Color.portalSoft)
        }.navigationTitle("Tratte e copertura")
    }
}

/// One system as a row of ticks: lit ones have GPS gates.
private struct SystemRow: View {
    let delay: Double
    let name: String
    let recognised: Int, census: Int
    var body: some View {
        VStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: name).font(.callout.weight(.semibold))
                Spacer()
                Text("\(recognised) su \(census)").font(.subheadline).foregroundStyle(Color.portalSoft)
            }
            HStack(spacing: 0) {
                let ticks = 36
                let lit = census > 0 ? Int((Double(recognised) / Double(census) * Double(ticks)).rounded()) : 0
                ForEach(0..<ticks, id: \.self) { i in
                    // They light up one after the other, each with a small stretch.
                    Drawn { drawn in
                        Capsule().fill(Color.portalInk.opacity(drawn && i < lit ? 1 : 0.22)).frame(width: 2.4, height: 14)
                            .scaleEffect(y: drawn || i >= lit ? 1 : 0.35)
                            .animation(.spring(duration: 0.45, bounce: 0.45).delay(delay + 0.014 * Double(i)), value: drawn)
                            .animation(.portalArrive(0.6), value: lit)
                    }
                    if i < ticks - 1 { Spacer(minLength: 0) }
                }
            }.accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}
