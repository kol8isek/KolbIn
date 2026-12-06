import SwiftUI

// Karta Složení portfolia na Přehledu podle Figmy: malý koláčový graf s počtem aktiv
// uprostřed a vedle něj podíly podle typu aktiva. „Detail“ otevře obrazovku
// Složení portfolia.
struct OverviewCompositionCard: View {
    let slices: [CompositionSlice]      // díly podle typu aktiva (PortfolioComposition)
    let assetCount: Int                 // kolik aktiv je ve složení
    let showDetail: () -> Void

    var body: some View {
        Card(spacing: 14) {
            SectionHeader(title: "Složení portfolia", actionTitle: "Detail", action: showDetail)

            HStack(spacing: 20) {
                CompositionDonut(slices: slices, size: 124, ringWidth: 19) {
                    VStack(spacing: 0) {
                        Text(assetCount.formatted())
                            .textStyle(.textBold)
                            .foregroundStyle(Color(.textPrimary))
                        Text(czechPlural(assetCount, one: "aktivum", few: "aktiva", many: "aktiv"))
                            .textStyle(.smallRegular)
                            .foregroundStyle(Color(.textSecondary))
                    }
                    .accessibilityElement(children: .combine)
                }

                VStack(spacing: 14) {
                    ForEach(Array(slices.enumerated()), id: \.element.id) { index, slice in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(compositionColor(at: index))
                                .frame(width: 10, height: 10)
                            Text(slice.title)
                                .textStyle(.descriptionRegular)
                                .foregroundStyle(Color(.textSecondary))
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(slice.share, format: compositionPercentFormat(slice.share))
                                .textStyle(.descriptionBold)
                                .foregroundStyle(Color(.textPrimary))
                        }
                        // VoiceOver přečte řádek najednou: „Akcie, 58 %“.
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }
}

#Preview {
    let slices = [
        CompositionSlice(id: "stock", title: "Akcie", value: 724_147, share: Decimal(58) / 100),
        CompositionSlice(id: "etf", title: "ETF", value: 337_103, share: Decimal(27) / 100),
        CompositionSlice(id: "crypto", title: "Krypto", value: 187_280, share: Decimal(15) / 100),
    ]
    return OverviewCompositionCard(slices: slices, assetCount: 24, showDetail: {})
        .padding()
        .background(Color(.bgCanvas))
        .environment(\.locale, Locale(identifier: "cs_CZ"))
}
