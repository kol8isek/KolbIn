import SwiftUI

// Detail aktiva. Zatím ukazuje hlavičku jako ve Figmě (logo, název, ticker, burza, typ)
// a kartu Informace. Cena, graf, vaše pozice, upozornění a novinky přibudou
// v dalších krocích (3.2, 4.2, 5.2, 6.1).
struct AssetDetailView: View {
    let asset: Asset

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header

                Card {
                    Label("Připravujeme", systemImage: "chart.line.uptrend.xyaxis")
                        .textStyle(.textBold)
                        .foregroundStyle(Color(.textPrimary))
                    Text("Cena, graf, vaše pozice a novinky k aktivu přibudou v dalších krocích.")
                        .textStyle(.textRegular)
                        .foregroundStyle(Color(.textSecondary))
                }

                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: "Informace")
                    informationCard
                }
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(Color(.bgCanvas))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var header: some View {
        HStack(spacing: 12) {
            AssetLogo(ticker: asset.displaySymbol, size: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(asset.name)
                    .textStyle(.heading2)
                    .foregroundStyle(Color(.textPrimary))
                Text(headerDetails)
                    .textStyle(.descriptionRegular)
                    .foregroundStyle(Color(.textSecondary))
            }
        }
        .accessibilityElement(children: .combine)
    }

    // „AAPL · US · Akcie“. U kryptoměny se burza vynechá – kód „CC“ by nic neřekl.
    private var headerDetails: String {
        var parts = [asset.displaySymbol]
        if let exchange = asset.exchange, asset.assetType != .crypto {
            parts.append(exchange)
        }
        parts.append(asset.assetType.title)
        return parts.joined(separator: " · ")
    }

    // Údaje o aktivu jako ve Figmě. Řádek bez hodnoty (kryptoměna nemá ISIN) se vynechá.
    private var informationCard: some View {
        Card(padding: 0, spacing: 0) {
            if let isin = asset.isin {
                InformationRow(label: "ISIN", value: isin)
                RowDivider(leading: 16)
            }
            if let exchange = asset.exchange, asset.assetType != .crypto {
                InformationRow(label: "Burza", value: exchange)
                RowDivider(leading: 16)
            }
            InformationRow(label: "Měna obchodování", value: asset.currency)
            RowDivider(leading: 16)
            InformationRow(label: "Typ", value: asset.assetType.title)
        }
    }
}

// Řádek karty Informace: popisek vlevo, hodnota vpravo.
private struct InformationRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label)
                .textStyle(.textRegular)
                .foregroundStyle(Color(.textSecondary))
            Spacer(minLength: 12)
            Text(value)
                .textStyle(.textBold)
                .foregroundStyle(Color(.textPrimary))
                // ISIN se kopíruje do jiných aplikací, proto jde text označit.
                .textSelection(.enabled)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }
}

#Preview("Akcie") {
    NavigationStack {
        AssetDetailView(asset: SampleData.assets[0])
    }
}

#Preview("Kryptoměna · tmavý") {
    NavigationStack {
        AssetDetailView(asset: SampleData.assets[3])
    }
    .preferredColorScheme(.dark)
}
