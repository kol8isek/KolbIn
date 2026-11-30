import SwiftUI

// Potvrzení a smazání transakce. Používá ho seznam transakcí (menu po podržení řádku)
// i formulář Upravit transakci:
//
//     .transactionDeleteConfirmation(for: $transactionToDelete) { dismiss() }
//
// Okno se ukáže, jakmile se do transactionToDelete uloží transakce. onDeleted se zavolá
// po úspěšném smazání (formulář se jím zavře).
private struct TransactionDeleteConfirmation: ViewModifier {
    @Binding var transaction: Transaction?
    let onDeleted: () -> Void

    @Environment(TransactionService.self) private var service
    @State private var errorMessage: String?

    func body(content: Content) -> some View {
        content
            .alert("Smazat transakci?", isPresented: isConfirming, presenting: transaction) { transaction in
                Button("Smazat", role: .destructive) {
                    Task { await delete(transaction) }
                }
                Button("Zrušit", role: .cancel) {}
            } message: { _ in
                Text("Transakce se smaže a všechno, co z ní vychází, se přepočítá. Tohle nejde vrátit.")
            }
            .alert("Transakci se nepodařilo smazat", isPresented: isShowingError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
    }

    // Okno je vidět, dokud je vybraná transakce ke smazání. Zavřením okna se výběr zruší.
    private var isConfirming: Binding<Bool> {
        Binding(
            get: { transaction != nil },
            set: { isShowing in
                if !isShowing {
                    transaction = nil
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

    private func delete(_ transaction: Transaction) async {
        do {
            try await service.delete(transaction)
            onDeleted()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

extension View {
    func transactionDeleteConfirmation(for transaction: Binding<Transaction?>,
                                       onDeleted: @escaping () -> Void = {}) -> some View {
        modifier(TransactionDeleteConfirmation(transaction: transaction, onDeleted: onDeleted))
    }
}
