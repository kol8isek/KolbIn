import SwiftUI

// Položky nabídky Sledovat v Detailu aktiva (hvězdička nahoře i tlačítko Sledovat):
// u každého seznamu zaškrtnutí, zda v něm aktivum je, a pod nimi Nový seznam…
// Klepnutí na seznam aktivum do seznamu přidá, nebo z něj odebere. Aktivum může být
// ve více seznamech, v tabulce asset je ale pořád jen jednou (viz WatchlistService.add).
struct WatchlistMenuItems: View {
    let asset: Asset
    // Otevře formulář nového seznamu.
    let createList: () -> Void
    // Ukáže chybu (českou hlášku), když se změna na serveru nepovede.
    let showError: (String) -> Void

    @Environment(WatchlistService.self) private var service

    var body: some View {
        // Section: seznamy jsou v nabídce oddělené čarou od položky Nový seznam…
        Section {
            ForEach(service.watchlists) { watchlist in
                // Toggle se v nabídce ukáže jako položka se zaškrtnutím.
                Toggle(watchlist.name, isOn: isInList(watchlist))
            }
        }
        Button("Nový seznam…", systemImage: "plus", action: createList)
    }

    // Je aktivum v seznamu? Klepnutí (změna hodnoty) ho na serveru přidá, nebo odebere.
    // Binding(get:set:) je vazba s vlastním čtením a zápisem místo proměnné @State.
    private func isInList(_ watchlist: Watchlist) -> Binding<Bool> {
        Binding(
            get: { service.contains(asset.id, in: watchlist) },
            set: { isOn in
                Task {
                    do {
                        if isOn {
                            try await service.add(asset, to: watchlist)
                        } else {
                            try await service.remove(asset.id, from: watchlist)
                        }
                    } catch {
                        showError(error.localizedDescription)
                    }
                }
            }
        )
    }
}
