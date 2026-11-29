import SwiftUI

// Detail účtu. Zatím ukazuje logo a popisek účtu a v menu … vpravo nahoře
// Upravit a Smazat (jako ve Figmě). Hodnota, graf a pozice přibudou v kroku 2.4,
// tlačítko Transakce v kroku 2.3.
struct PortfolioDetailView: View {
    let portfolioId: Int

    @Environment(PortfolioService.self) private var service
    @Environment(\.dismiss) private var dismiss

    @State private var isEditing = false
    @State private var portfolioToDelete: Portfolio?

    // Aktuální verze účtu ze služby. Obrazovka dostane jen id, takže se po úpravě
    // sama překreslí s novými údaji.
    private var portfolio: Portfolio? {
        service.portfolios.first { $0.id == portfolioId }
    }

    var body: some View {
        Group {
            if let portfolio {
                content(for: portfolio)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.bgCanvas))
        .navigationTitle(portfolio?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let portfolio {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Upravit", systemImage: "pencil") {
                            isEditing = true
                        }
                        Button("Smazat", systemImage: "trash", role: .destructive) {
                            portfolioToDelete = portfolio
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .accessibilityLabel("Další akce")
                }
            }
        }
        .sheet(isPresented: $isEditing) {
            if let portfolio {
                PortfolioFormView(portfolio: portfolio)
            }
        }
        // Po smazání se detail zavře a uživatel je zpátky v seznamu.
        .portfolioDeleteConfirmation(for: $portfolioToDelete) {
            dismiss()
        }
    }

    private func content(for portfolio: Portfolio) -> some View {
        let broker = service.broker(for: portfolio)
        let date = portfolio.createdAt.formatted(date: .numeric, time: .omitted)
        let subtitle = (portfolio.detailParts(broker: broker) + ["založeno \(date)"]).joined(separator: " · ")

        return ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 12) {
                    PortfolioLogo(portfolio: portfolio, broker: broker, size: 64)
                    Text(subtitle)
                        .textStyle(.descriptionRegular)
                        .foregroundStyle(Color(.textSecondary))
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 8)

                Card {
                    Label("Připravujeme", systemImage: "chart.line.uptrend.xyaxis")
                        .textStyle(.textBold)
                        .foregroundStyle(Color(.textPrimary))
                    Text("Hodnota, zisk a pozice účtu přibudou v kroku 2.4, transakce v kroku 2.3.")
                        .textStyle(.textRegular)
                        .foregroundStyle(Color(.textSecondary))
                }
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.bottom, 24)
        }
    }
}

#Preview {
    NavigationStack {
        PortfolioDetailView(portfolioId: 1)
    }
    .environment(PortfolioService(portfolios: SampleData.portfolios, brokers: SampleData.brokers))
    .environment(\.locale, Locale(identifier: "cs_CZ"))
}
