import SwiftUI

// Karta účtu v seznamu Portfolia: logo brokera, název a popisek (popis · měna · od data).
// Hodnota účtu, změna a graf přibudou v krocích 2.4 a 4.x, až budou transakce a ceny.
struct PortfolioCard: View {
    let portfolio: Portfolio
    let broker: Broker?

    var body: some View {
        Card(padding: 20) {
            HStack(spacing: 12) {
                PortfolioLogo(portfolio: portfolio, broker: broker)

                VStack(alignment: .leading, spacing: 2) {
                    Text(portfolio.name)
                        .textStyle(.heading3)
                        .foregroundStyle(Color(.textPrimary))
                    Text(subtitle)
                        .textStyle(.descriptionRegular)
                        .foregroundStyle(Color(.textSecondary))
                }
                .lineLimit(1)

                Spacer(minLength: 8)

                Image(systemName: "chevron.right")
                    .iconFont(size: 14, weight: .semibold)
                    .foregroundStyle(Color(.textTertiary))
                    .accessibilityHidden(true)
            }
        }
        // VoiceOver přečte kartu jako jeden celek: název a popisek.
        .accessibilityElement(children: .combine)
    }

    // Datum se formátuje podle nastavení telefonu, česky „3. 2. 2022“.
    private var subtitle: String {
        let date = portfolio.createdAt.formatted(date: .numeric, time: .omitted)
        return (portfolio.detailParts(broker: broker) + ["od \(date)"]).joined(separator: " · ")
    }
}

// Logo účtu: zkratka brokera v kolečku. Účet bez brokera ze seznamu má zkratku
// ze svého názvu.
struct PortfolioLogo: View {
    let portfolio: Portfolio
    let broker: Broker?
    var size: CGFloat = 44

    var body: some View {
        AssetLogo(ticker: logoAbbreviation(for: broker?.name ?? portfolio.name), size: size)
    }
}

#Preview {
    VStack(spacing: 16) {
        ForEach(SampleData.portfolios) { portfolio in
            PortfolioCard(portfolio: portfolio,
                          broker: SampleData.brokers.first { $0.id == portfolio.brokerId })
        }
    }
    .padding()
    .background(Color(.bgCanvas))
    .environment(\.locale, Locale(identifier: "cs_CZ"))
}
