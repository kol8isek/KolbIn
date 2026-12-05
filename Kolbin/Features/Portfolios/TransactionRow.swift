import SwiftUI

// Řádek transakce jako ve Figmě: dlaždice s ikonou podle typu, nadpis „Nákup · Apple“,
// pod ním podrobnosti a vpravo částka se znaménkem v korunách. Když kurz ČNB chybí,
// je vpravo částka v měně obchodu.
struct TransactionRow: View {
    let transaction: Transaction
    let asset: Asset?
    // Částka transakce v korunách (kurzem ze dne obchodu), nil = kurz chybí.
    let czkAmount: Decimal?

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

            amountText
                .textStyle(.textBold)
                .foregroundStyle(amountColor)
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    // Částka podle nastavení telefonu se znaménkem: v korunách celá jako ve Figmě
    // („−65 787 Kč“), bez kurzu v měně obchodu („−2 785,80 US$“).
    private var amountText: Text {
        if let czkAmount {
            return Text(czkAmount, format: .currency(code: "CZK").precision(.fractionLength(0)).sign(strategy: .always()))
        }
        return Text(transaction.amount, format: .currency(code: transaction.currency).sign(strategy: .always()))
    }

    // „Nákup · Apple Inc.“, u poplatku bez aktiva jen „Poplatek“.
    private var title: String {
        guard let asset else { return transaction.type.title }
        return "\(transaction.type.title) · \(asset.name)"
    }

    // Podrobnosti pod nadpisem podle typu:
    // nákup a prodej „12 ks × 232,15 US$ · 21. 10.“, dividenda „sražená daň 1,50 US$ · 15. 10.“,
    // poplatek „Konverze měny · 2. 10.“. Datum je bez roku, ten je v nadpisu měsíce.
    // U dividendy a poplatku v cizí měně je na začátku i původní částka („78,20 US$ · …“),
    // vpravo je totiž přepočtená na koruny.
    private var details: String {
        var parts: [String] = []
        switch transaction.type {
        case .buy, .sell:
            let quantity = transaction.quantity.formatted(.number.precision(.fractionLength(0...8)))
            let price = transaction.pricePerUnit.formatted(.currency(code: transaction.currency)
                .precision(.fractionLength(2...8)))
            parts.append("\(quantity) \(asset?.quantityUnit ?? "ks") × \(price)")
        case .dividend, .fee:
            if transaction.currency != "CZK" && czkAmount != nil {
                parts.append(abs(transaction.amount).formatted(.currency(code: transaction.currency)))
            }
            if transaction.type == .dividend && transaction.fee > 0 {
                parts.append("sražená daň \(transaction.fee.formatted(.currency(code: transaction.currency)))")
            }
            if transaction.type == .fee, let note = transaction.note {
                parts.append(note)
            }
        }
        parts.append(DateOnly.dayAndMonth(transaction.tradeDate))
        return parts.joined(separator: " · ")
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
    let converter = CurrencyConverter(rates: SampleData.rates)
    return Card(padding: 0, spacing: 0) {
        ForEach(SampleData.transactions) { transaction in
            TransactionRow(transaction: transaction,
                           asset: SampleData.assets.first { $0.id == transaction.assetId },
                           czkAmount: converter.czk(transaction.amount, currency: transaction.currency,
                                                    on: transaction.tradeDate))
        }
    }
    .padding()
    .background(Color(.bgCanvas))
    .environment(\.locale, Locale(identifier: "cs_CZ"))
}
