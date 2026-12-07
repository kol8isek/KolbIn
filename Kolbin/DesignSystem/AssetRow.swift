import SwiftUI

// Řádek aktiva z Figmy: kolečko se zkratkou, název, detail, hodnota a změna.
// Řádek má vlastní okraje, proto se do karty vkládá jako Card(padding: 0, spacing: 0).
//
//     AssetRow(ticker: "AAPL", name: "Apple", detail: "12 ks · XTB",
//              value: 65784, currencyCode: "CZK", change: …)
//
// Částky se formátují podle nastavení telefonu, v češtině tedy „65 784 Kč“.
// Řádek seznamu sledovaných má navíc malý graf ceny za poslední měsíc (chartPoints).
struct AssetRow: View {
    let ticker: String          // zkratka v kolečku, např. „AAPL“
    let name: String            // např. „Apple“
    let detail: String          // např. „12 ks · XTB“
    let value: Decimal?         // hodnota pozice nebo cena; nil = cena zatím není („Bez ceny“)
    let currencyCode: String    // měna hodnoty, např. „CZK“
    var change: Decimal? = nil  // změna jako podíl: 0,024 znamená 2,4 %
    var valueDecimals = 0       // desetinná místa hodnoty; levná aktiva mají cenu s haléři
    var chartPoints: [ValuePoint]? = nil  // malý graf mezi názvem a hodnotou; nil = bez grafu
    var hasAlert = false        // zvonek za názvem: aktivum má zapnuté cenové upozornění

    // Velikost textu nastavená v telefonu (Dynamic Type).
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // Při největších velikostech textu (pro zrakově postižené) by se název a hodnota
        // vedle sebe nevešly a ořízly by se. Hodnota se proto přesune pod název.
        let isLargeText = dynamicTypeSize.isAccessibilitySize
        let layout = isLargeText
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 12))

        HStack(spacing: 12) {
            AssetLogo(ticker: ticker)

            layout {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(name)
                            .textStyle(.textBold)
                            .foregroundStyle(Color(.textPrimary))
                        if hasAlert {
                            Image(systemName: "bell")
                                .iconFont(size: 13, weight: .semibold)
                                .foregroundStyle(Color(.textBrand))
                                .accessibilityLabel("Nastavené cenové upozornění")
                        }
                    }
                    Text(detail)
                        .textStyle(.descriptionRegular)
                        .foregroundStyle(Color(.textSecondary))
                }
                .lineLimit(isLargeText ? nil : 1)
                .frame(maxWidth: .infinity, alignment: .leading)

                // Malý graf je jen ozdoba. Při největším písmu by se vedle textu nevešel,
                // proto se vynechá.
                if let chartPoints, !isLargeText {
                    Sparkline(points: chartPoints)
                        .frame(width: 56, height: 26)
                    // Sloupec s cenou má u řádků s grafem stejnou šířku (84 bodů jako ve Figmě),
                    // aby byly grafy všech řádků pod sebou. Delší cena („2 231 080 Kč“) má
                    // přednost (layoutPriority) – zkrátí se raději název než cena.
                    valueColumn(isLargeText: isLargeText)
                        .frame(minWidth: 84, alignment: .trailing)
                        .layoutPriority(1)
                } else {
                    valueColumn(isLargeText: isLargeText)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        // Celý řádek reaguje na klepnutí, i mezera uprostřed.
        .contentShape(Rectangle())
    }

    // Hodnota (nebo „Bez ceny“) a pod ní změna.
    private func valueColumn(isLargeText: Bool) -> some View {
        VStack(alignment: isLargeText ? .leading : .trailing, spacing: 2) {
            if let value {
                // Celé částky bez haléřů jako ve Figmě, jen levná aktiva s haléři (valueDecimals).
                Text(value, format: .currency(code: currencyCode).precision(.fractionLength(valueDecimals)))
                    .textStyle(.textBold)
                    .monospacedDigit()
                    .foregroundStyle(Color(.textPrimary))
                    .numberTransition(value: value)
            } else {
                Text("Bez ceny")
                    .textStyle(.descriptionRegular)
                    .foregroundStyle(Color(.textTertiary))
            }
            if let change {
                ChangeLabel(change: change)
            }
        }
        .lineLimit(1)
    }
}

// Kolečko se zkratkou aktiva. Všechna kolečka mají jednotnou barvu značky
// (barvy firem z Figmy nejsou v design systému a databáze je u aktiv nemá).
struct AssetLogo: View {
    let ticker: String
    var size: CGFloat = 44   // průměr kolečka; větší logo je v Detailu účtu

    var body: some View {
        Text(ticker)
            // Ve větším kolečku je i větší písmo.
            .textStyle(size >= 60 ? .smallBold : .microBold)
            .foregroundStyle(Color(.textOnBrand))
            .lineLimit(1)
            .minimumScaleFactor(0.6)   // delší zkratka se zmenší, aby se vešla
            .padding(.horizontal, 4)
            .frame(width: size, height: size)
            .background(Color(.bgBrand), in: Circle())
            // Kolečko má pevnou velikost, proto zkratka roste s velikostí textu jen
            // do určité míry. Je jen ozdobná – název aktiva je čitelný v řádku vedle.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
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
                    .iconFont(size: 11, weight: .bold)
            }
            Text(abs(change), format: .percent.precision(.fractionLength(1)))
                .textStyle(.descriptionBold)
                .monospacedDigit()
                .numberTransition(value: change)
        }
        .foregroundStyle(Self.color(for: change))
        // VoiceOver šipku nevidí, proto dostane číslo i se znaménkem („+3,2 %“).
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(change, format: .percent.precision(.fractionLength(1)).sign(strategy: .always())))
    }

    // Barva změny: růst zelený, pokles červený, beze změny šedý (i pro text vedle štítku).
    static func color(for change: Decimal) -> Color {
        if change > 0 {
            return Color(.statusPositive)
        } else if change < 0 {
            return Color(.statusNegative)
        } else {
            return Color(.textSecondary)
        }
    }
}
