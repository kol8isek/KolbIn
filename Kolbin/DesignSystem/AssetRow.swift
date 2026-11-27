import SwiftUI

// Řádek aktiva z Figmy: kolečko se zkratkou, název, detail, hodnota a změna.
// Řádek má vlastní okraje, proto se do karty vkládá jako Card(padding: 0, spacing: 0).
//
//     AssetRow(ticker: "AAPL", name: "Apple", detail: "12 ks · XTB",
//              value: 65784, currencyCode: "CZK", change: …)
//
// Částky se formátují podle nastavení telefonu, v češtině tedy „65 784 Kč“.
struct AssetRow: View {
    let ticker: String          // zkratka v kolečku, např. „AAPL“
    let name: String            // např. „Apple“
    let detail: String          // např. „12 ks · XTB“
    let value: Decimal          // hodnota pozice nebo cena
    let currencyCode: String    // měna hodnoty, např. „CZK“
    var change: Decimal? = nil  // změna jako podíl: 0,024 znamená 2,4 %

    var body: some View {
        HStack(spacing: 12) {
            AssetLogo(ticker: ticker)

            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .textStyle(.textBold)
                    .foregroundStyle(Color(.textPrimary))
                Text(detail)
                    .textStyle(.descriptionRegular)
                    .foregroundStyle(Color(.textSecondary))
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: 2) {
                // Celé částky bez haléřů, jako ve Figmě.
                Text(value, format: .currency(code: currencyCode).precision(.fractionLength(0)))
                    .textStyle(.textBold)
                    .monospacedDigit()
                    .foregroundStyle(Color(.textPrimary))
                if let change {
                    ChangeLabel(change: change)
                }
            }
            .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

// Kolečko se zkratkou aktiva. Všechna kolečka mají jednotnou barvu značky
// (barvy firem z Figmy nejsou v design systému a databáze je u aktiv nemá).
struct AssetLogo: View {
    let ticker: String

    var body: some View {
        Text(ticker)
            .textStyle(.microBold)
            .foregroundStyle(Color(.textOnBrand))
            .lineLimit(1)
            .minimumScaleFactor(0.7)   // delší zkratka se zmenší, aby se vešla
            .padding(.horizontal, 4)
            .frame(width: 44, height: 44)
            .background(Color(.bgBrand), in: Circle())
            .accessibilityHidden(true) // VoiceOver přečte název aktiva z řádku
    }
}

// Změna hodnoty: šipka a procenta. Růst je zelený, pokles červený, beze změny šedý.
// Znaménko nahrazuje šipka, proto se zobrazí hodnota bez minusu („↘ 1,1 %“).
struct ChangeLabel: View {
    let change: Decimal   // podíl: 0,032 znamená 3,2 %

    var body: some View {
        HStack(spacing: 2) {
            if change != 0 {
                Image(systemName: change > 0 ? "arrow.up.right" : "arrow.down.right")
                    .font(.system(size: 11, weight: .bold))
            }
            Text(abs(change), format: .percent.precision(.fractionLength(1)))
                .textStyle(.descriptionBold)
                .monospacedDigit()
        }
        .foregroundStyle(color)
        // VoiceOver šipku nevidí, proto dostane číslo i se znaménkem („+3,2 %“).
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(change, format: .percent.precision(.fractionLength(1)).sign(strategy: .always())))
    }

    private var color: Color {
        if change > 0 {
            return Color(.statusPositive)
        } else if change < 0 {
            return Color(.statusNegative)
        } else {
            return Color(.textSecondary)
        }
    }
}
