import SwiftUI

// Pozice účtu podle Figmy: nadpis „Pozice (9)“ s řazením a karta s řádky aktiv.
// Nejdřív je vidět pět pozic, zbytek ukáže tlačítko „Zobrazit všech 9 pozic“.
// Klepnutí na pozici otevře Detail aktiva.
struct PositionsCard: View {
    let positions: [Position]

    @State private var sort: PositionSort = .value
    @State private var showsAll = false

    // Kolik pozic je vidět, než uživatel klepne na „Zobrazit všech“.
    private let collapsedCount = 5

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            let sorted = sort.sorted(positions)
            let shown = showsAll ? sorted : Array(sorted.prefix(collapsedCount))

            Card(padding: 0, spacing: 0) {
                ForEach(shown) { position in
                    NavigationLink(value: position.asset) {
                        AssetRow(ticker: position.asset.displaySymbol,
                                 name: position.asset.name,
                                 detail: details(of: position),
                                 value: position.value,
                                 currencyCode: "CZK",
                                 change: position.unrealizedPercent)
                    }
                    .buttonStyle(PressableButtonStyle())

                    if position.id != shown.last?.id {
                        RowDivider(leading: 72)
                    }
                }

                if positions.count > collapsedCount {
                    Button {
                        withAnimation(.snappy) {
                            showsAll.toggle()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(showsAll ? "Zobrazit méně" : "Zobrazit všech \(positions.count) pozic")
                            Image(systemName: showsAll ? "chevron.up" : "chevron.right")
                                .iconFont(size: 12, weight: .semibold)
                        }
                        .textStyle(.descriptionBold)
                        .foregroundStyle(Color(.textBrand))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // „Pozice (9)“ a vpravo nabídka řazení („Podle hodnoty“).
    private var header: some View {
        HStack {
            Text("Pozice (\(positions.count))")
                .textStyle(.heading3)
                .foregroundStyle(Color(.textPrimary))
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            Menu {
                Picker("Řazení", selection: $sort) {
                    ForEach(PositionSort.allCases, id: \.self) { sort in
                        Text(sort.title).tag(sort)
                    }
                }
            } label: {
                HStack(spacing: 2) {
                    Text(sort.title)
                    Image(systemName: "chevron.down")
                        .iconFont(size: 12, weight: .semibold)
                }
                .textStyle(.descriptionBold)
                .foregroundStyle(Color(.textBrand))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
        }
    }

    // „12 ks · prům. 4 050 Kč“, u kryptoměny „0,004 BTC · prům. 2 210 000 Kč“.
    private func details(of position: Position) -> String {
        let quantity = position.quantity.formatted(.number.precision(.fractionLength(0...8)))
        // Levná aktiva (pod 100 Kč) s haléři, jinak celé koruny.
        let decimals = position.averagePrice < 100 ? 2 : 0
        let average = position.averagePrice.formatted(.currency(code: "CZK").precision(.fractionLength(decimals)))
        return "\(quantity) \(position.asset.quantityUnit) · prům. \(average)"
    }
}

// Řazení pozic.
enum PositionSort: CaseIterable {
    case value, profit, name

    var title: String {
        switch self {
        case .value: return "Podle hodnoty"
        case .profit: return "Podle zisku"
        case .name: return "Podle názvu"
        }
    }

    // Seřadí pozice. Pozice bez hodnoty (bez ceny) jsou u hodnoty a zisku na konci.
    func sorted(_ positions: [Position]) -> [Position] {
        switch self {
        case .value:
            return positions.sorted { ($0.value ?? -1) > ($1.value ?? -1) }
        case .profit:
            return positions.sorted { ($0.unrealizedPercent ?? -1_000) > ($1.unrealizedPercent ?? -1_000) }
        case .name:
            return positions.sorted { $0.asset.name.localizedStandardCompare($1.asset.name) == .orderedAscending }
        }
    }
}
