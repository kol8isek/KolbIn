import SwiftUI

// Řádek transakce jako ve Figmě: dlaždice s ikonou podle typu, nadpis „Nákup · Apple“,
// pod ním podrobnosti a vpravo částka se znaménkem. Částky jsou zatím v měně obchodu,
// přepočet na koruny přibude s kurzy ČNB v kroku 3.1.
struct TransactionRow: View {
    let transaction: Transaction
    let asset: Asset?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: transaction.type.icon)
                .iconFont(size: 17, weight: .semibold)
                .foregroundStyle(iconColor)
                .frame(width: 44, height: 44)
                .background(tileColor, in: RoundedRectangle(cornerRadius: 14))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .textStyle(.textBold)
                    .foregroundStyle(Color(.textPrimary))
                    .lineLimit(1)
                // Dva řádky: u částek v cizí měně by se jinak datum na konci useklo.
                Text(details)
                    .textStyle(.descriptionRegular)
                    .foregroundStyle(Color(.textSecondary))
                    .lineLimit(2)
            }

            Spacer(minLength: 8)

            // Částka podle nastavení telefonu se znaménkem: „−2 785,80 US$“, „+92,00 US$“.
            Text(transaction.amount, format: .currency(code: transaction.currency).sign(strategy: .always()))
                .textStyle(.textBold)
                .foregroundStyle(amountColor)
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    // „Nákup · Apple Inc.“, u poplatku bez aktiva jen „Poplatek“.
    private var title: String {
        guard let asset else { return transaction.type.title }
        return "\(transaction.type.title) · \(asset.name)"
    }

    // Podrobnosti pod nadpisem podle typu:
    // nákup a prodej „12 ks × 232,15 US$ · 21. 10.“, dividenda „sražená daň 1,50 US$ · 15. 10.“,
    // poplatek „Konverze měny · 2. 10.“. Datum je bez roku, ten je v nadpisu měsíce.
    private var details: String {
        let date = DateOnly.dayAndMonth(transaction.tradeDate)
        switch transaction.type {
        case .buy, .sell:
            let quantity = transaction.quantity.formatted(.number.precision(.fractionLength(0...8)))
            let price = transaction.pricePerUnit.formatted(.currency(code: transaction.currency)
                .precision(.fractionLength(2...8)))
            return "\(quantity) \(unit) × \(price) · \(date)"
        case .dividend:
            guard transaction.fee > 0 else { return date }
            let tax = transaction.fee.formatted(.currency(code: transaction.currency))
            return "sražená daň \(tax) · \(date)"
        case .fee:
            guard let note = transaction.note else { return date }
            return "\(note) · \(date)"
        }
    }

    // Jednotka množství: u kryptoměny ticker („0,004 BTC“), jinak kusy.
    private var unit: String {
        guard let asset, asset.assetType == .crypto else { return "ks" }
        return asset.displaySymbol
    }

    // Barvy podle Figmy: nákup modrý, prodej a dividenda zelené, poplatek oranžový
    // s červenou částkou. Částka nákupu je černá – nákup není ztráta.
    private var iconColor: Color {
        switch transaction.type {
        case .buy: return Color(.textBrand)
        case .sell, .dividend: return Color(.statusPositive)
        case .fee: return Color(.statusWarning)
        }
    }

    private var tileColor: Color {
        switch transaction.type {
        case .buy: return Color(.bgBrandSoft)
        case .sell, .dividend: return Color(.statusPositiveSoft)
        case .fee: return Color(.statusWarningSoft)
        }
    }

    private var amountColor: Color {
        switch transaction.type {
        case .buy: return Color(.textPrimary)
        case .sell, .dividend: return Color(.statusPositive)
        case .fee: return Color(.statusNegative)
        }
    }
}

#Preview {
    Card(padding: 0, spacing: 0) {
        ForEach(SampleData.transactions) { transaction in
            TransactionRow(transaction: transaction,
                           asset: SampleData.assets.first { $0.id == transaction.assetId })
        }
    }
    .padding()
    .background(Color(.bgCanvas))
    .environment(\.locale, Locale(identifier: "cs_CZ"))
}
