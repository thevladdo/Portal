import SwiftUI

struct CarPlaySetup: View {
    @Environment(\.openURL) private var openURL
    var body: some View {
        SettingsPage {
            settingsGroup {
                Text("Quando ti colleghi").font(.headline)
                Text(
                    "In Comandi Rapidi crea l’automazione CarPlay → Si connette, con Esegui immediatamente. Aggiungi «Avvia Portal con CarPlay», poi «Apri app» con Portal."
                )
            }
            settingsGroup {
                Text("Quando ti scolleghi").font(.headline)
                Text(
                    "Crea anche CarPlay → Si disconnette, con «Disconnetti Portal da CarPlay». Se non ti ricolleghi entro 30 secondi, chiudiamo la misura."
                )
            }
            Text(
                "Serve la posizione precisa. iOS può chiederti di sbloccare l’iPhone. Dopo Termina, si riparte alla prossima connessione."
            ).font(.footnote).foregroundStyle(Color.portalSoft).padding(.horizontal, 20).padding(.vertical, 12)
            Button("Apri Comandi Rapidi") { if let url = URL(string: "shortcuts://") { openURL(url) } }.buttonStyle(PortalPrimaryButton())
                .padding(.horizontal, 8)
        }.navigationTitle("CarPlay")
    }
}
