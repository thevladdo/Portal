import SwiftUI

/// Pick a vehicle, or edit it in place: the page always shows the one in the form.
struct VehiclesPage: View {
    @Environment(Garage.self) private var garage
    @State private var draft = Vehicle()
    @State private var deleting = false
    @State private var newTires = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var isNew: Bool { !garage.all.contains { $0.id == draft.id } }
    private var valid: Bool {
        !draft.make.trimmingCharacters(in: .whitespaces).isEmpty && !draft.model.trimmingCharacters(in: .whitespaces).isEmpty
            && (draft.tire.isEmpty || draft.diameterMM != nil)
            && (draft.year.isEmpty || (1900...2100).contains(Int(draft.year) ?? 0))
    }
    var body: some View {
        HeroPage(height: 276) {
            ZStack {
                // The tyre rolls in, and rolls again when its size changes.
                Drawn { drawn in
                    ZStack {
                        DotRing(count: 54, dot: 2.2, dim: 0.95).frame(width: 236, height: 236)
                        DotRing(count: 34, dot: 2, dim: 0.5).frame(width: 152, height: 152)
                    }
                    .rotationEffect(.degrees(reduced ? 0 : drawn ? 3 * ((draft.diameterMM ?? 600) - 600) : -120))
                    .animation(.portalArrive(1.6), value: drawn).animation(.portalArrive(1.2), value: draft.diameterMM)
                }
                VStack(spacing: 2) {
                    Text(verbatim: draft.diameterMM.map { Int($0.rounded()).formatted(.number.grouping(.never)) } ?? "—")
                        .font(.portalNumber(46, weight: .medium)).contentTransition(.numericText())
                        .animation(reduced ? nil : .portalArrive(0.8), value: draft.diameterMM).accessibilityIdentifier("tireDiameter")
                    Text("mm di diametro").font(.footnote.weight(.medium)).multilineTextAlignment(.center).frame(maxWidth: 110)
                }
            }
            .frame(maxWidth: .infinity).padding(.top, 8).padding(.bottom, 32)
        } content: {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 3), GridItem(.flexible())], spacing: 3) {
                ForEach(garage.all) { vehicle in
                    let selected = vehicle.id == draft.id
                    Button {
                        garage.select(vehicle)
                        withAnimation(.snappy) { draft = vehicle }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(vehicle.title).font(.callout.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                            Text(verbatim: vehicle.engine.isEmpty ? "—" : vehicle.engine).font(.footnote).opacity(0.74).lineLimit(1)
                        }
                        .foregroundStyle(selected ? Color.portalOnSolid : .portalInk)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.vertical, 18)
                        .background(selected ? Color.portalSolid : .portalCard, in: .rect(cornerRadius: 30, style: .continuous))
                    }
                    .buttonStyle(PortalPress()).accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.bottom, 5)
            HStack(spacing: 3) {
                field("Marca", $draft.make, "Fiat")
                field("Modello", $draft.model, "Tipo")
            }
            HStack(spacing: 3) {
                field("Motore", $draft.engine, "1.6")
                field("Anno", $draft.year, "2021").keyboardType(.numberPad)
            }
            HStack(spacing: 3) {
                field("Pneumatici", $draft.tire, "205/55 R16").textInputAutocapitalization(.characters)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Circonferenza").font(.footnote).foregroundStyle(Color.portalSoft)
                    Text(verbatim: draft.diameterMM.map { Int(($0 * .pi).rounded()).formatted() + " mm" } ?? "—")
                        .font(.headline.weight(.medium)).frame(minHeight: 26)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.vertical, 13)
                .portalCard(.portalMiddle).accessibilityElement(children: .combine)
            }
            if !draft.tire.isEmpty && draft.diameterMM == nil {
                Text("Scrivi la misura così: 205/55 R16.").font(.footnote).foregroundStyle(Color.portalLimit)
                    .padding(.horizontal, 20).padding(.top, 8)
            }
            Button("Salva veicolo") {
                let old = garage.all.first { $0.id == draft.id }
                // Another size with points already saved: new tyres and a corrected typo need opposite treatment.
                if let old, !old.points.isEmpty, let before = old.diameterMM, let now = draft.diameterMM, before != now {
                    newTires = true
                } else {
                    save()
                }
            }
            .buttonStyle(PortalPrimaryButton()).disabled(!valid || garage.all.contains(draft))
            .padding(.horizontal, 8).padding(.top, 14)
            if garage.all.count > 1 && !isNew {
                Button("Elimina questo veicolo", role: .destructive) { deleting = true }
                    .buttonStyle(PortalQuietButton(plain: true)).frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("Veicoli e pneumatici")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Aggiungi veicolo", systemImage: "plus") { withAnimation(.snappy) { draft = Vehicle() } }.disabled(isNew)
            }
        }
        .sensoryFeedback(.success, trigger: garage.all.map(\.title))
        .onAppear { draft = garage.current }
        .confirmationDialog("Hai cambiato gomme?", isPresented: $newTires, titleVisibility: .visible) {
            Button("Sì, gomme nuove") { save() }
            Button("No, ho corretto la misura") { save(corrected: true) }
        } message: {
            Text("I punti di calibrazione li hai presi con quelle di prima. Se le hai cambiate, li adattiamo alla misura nuova.")
        }
        .confirmationDialog(
            "Eliminiamo il veicolo? Se ne vanno anche i suoi punti di calibrazione.", isPresented: $deleting, titleVisibility: .visible
        ) {
            Button("Elimina", role: .destructive) {
                garage.removeCurrent()
                withAnimation { draft = garage.current }
            }
        }
    }
    private func save(corrected: Bool = false) {
        garage.save(draft, corrected: corrected)
        // The saved points know their tyres: the form must match them.
        draft = garage.current
    }
    private func field(_ title: LocalizedStringKey, _ text: Binding<String>, _ example: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.footnote).foregroundStyle(Color.portalSoft).accessibilityHidden(true)
            TextField(title, text: text, prompt: Text(verbatim: example).foregroundStyle(Color.portalSoft.opacity(0.6)))
                .font(.headline.weight(.medium)).frame(minHeight: 26).accessibilityLabel(title)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.vertical, 13)
        .portalCard(.portalMiddle)
    }
}
