import SwiftUI

// Potvrzení a smazání účtu. Používá ho seznam účtů (menu po podržení karty)
// i Detail účtu (menu …), proto je napsané jen jednou jako úprava obrazovky:
//
//     .portfolioDeleteConfirmation(for: $portfolioToDelete) { dismiss() }
//
// Okno se ukáže, jakmile se do portfolioToDelete uloží účet. onDeleted se zavolá
// po úspěšném smazání (Detail účtu se jím zavře).
private struct PortfolioDeleteConfirmation: ViewModifier {
    @Binding var portfolio: Portfolio?
    let onDeleted: () -> Void

    @Environment(PortfolioService.self) private var service
    @Environment(TransactionService.self) private var transactionService
    @State private var errorMessage: String?

    func body(content: Content) -> some View {
        content
            // presenting: okno dostane vybraný účet a pracuje s ním, i když se výběr
            // při zavírání okna vynuluje.
            .alert("Smazat účet?", isPresented: isConfirming, presenting: portfolio) { portfolio in
                Button("Smazat", role: .destructive) {
                    Task { await delete(portfolio) }
                }
                Button("Zrušit", role: .cancel) {}
            } message: { portfolio in
                Text("Účet „\(portfolio.name)“ se smaže i se všemi transakcemi. Tohle nejde vrátit.")
            }
            .alert("Účet se nepodařilo smazat", isPresented: isShowingError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
    }

    // Okno je vidět, dokud je vybraný účet ke smazání. Zavřením okna se výběr zruší.
    private var isConfirming: Binding<Bool> {
        Binding(
            get: { portfolio != nil },
            set: { isShowing in
                if !isShowing {
                    portfolio = nil
                }
            }
        )
    }

    private var isShowingError: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { isShowing in
                if !isShowing {
                    errorMessage = nil
                }
            }
        )
    }

    private func delete(_ portfolio: Portfolio) async {
        do {
            try await service.delete(portfolio)
            // Transakce účtu smazala databáze, z paměti aplikace se odeberou tady.
            transactionService.forgetTransactions(inPortfolio: portfolio.id)
            onDeleted()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

extension View {
    func portfolioDeleteConfirmation(for portfolio: Binding<Portfolio?>,
                                     onDeleted: @escaping () -> Void = {}) -> some View {
        modifier(PortfolioDeleteConfirmation(portfolio: portfolio, onDeleted: onDeleted))
    }
}
