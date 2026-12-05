import SwiftUI

// Karta se čtyřmi částkami účtu podle Figmy: Vloženo, Nerealizovaný zisk,
// Realizovaný zisk a Dividendy. Pod nimi řádek Poplatky, když nějaké jsou.
// Všechny částky jsou v korunách, celé (bez haléřů) jako ve Figmě.
struct PortfolioStatsCard: View {
    let summary: PortfolioSummary

    var body: some View {
        Card(padding: 12, spacing: 12) {
            // Grid: mřížka 2 × 2, sloupce mají stejnou šířku.
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    StatTile(title: "Vloženo", value: summary.invested)
                    StatTile(title: "Nerealizovaný zisk", value: summary.unrealizedProfit, isProfit: true)
                }
                GridRow {
                    StatTile(title: "Realizovaný zisk", value: summary.realizedProfit, isProfit: true)
                    StatTile(title: "Dividendy", value: summary.dividends)
                }
            }

            if summary.fees > 0 {
                HStack {
                    Text("Poplatky")
                        .textStyle(.descriptionRegular)
                        .foregroundStyle(Color(.textSecondary))
                    Spacer()
                    Text(-summary.fees, format: .currency(code: "CZK").precision(.fractionLength(0)))
                        .textStyle(.textBold)
                        .foregroundStyle(Color(.statusNegative))
                }
                .padding(.horizontal, 4)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// Jedna dlaždice: popisek a částka. Zisk má znaménko a barvu (zelená růst, červená ztráta).
// isCompact: menší písmo a okraje pro tři dlaždice vedle sebe (souhrn v Portfoliích).
struct StatTile: View {
    let title: String
    let value: Decimal
    var isProfit = false
    var isCompact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .textStyle(isCompact ? .smallRegular : .descriptionRegular)
                .foregroundStyle(Color(.textSecondary))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(value, format: isProfit
                 ? .currency(code: "CZK").precision(.fractionLength(0)).sign(strategy: .always(showZero: false))
                 : .currency(code: "CZK").precision(.fractionLength(0)))
                .textStyle(isCompact ? .textBold : .heading3)
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(isCompact ? 12 : 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.bgSurface2), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }

    private var color: Color {
        guard isProfit, value != 0 else { return Color(.textPrimary) }
        return value > 0 ? Color(.statusPositive) : Color(.statusNegative)
    }
}
