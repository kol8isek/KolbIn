import Foundation

// Rozepsaná transakce z formuláře Nová transakce – čísla tak, jak je uživatel napsal
// (jako text). validated() je zkontroluje a převede na TransactionInput pro databázi.
// Equatable: formulář porovná rozepsanou transakci s původní a pozná neuložené změny.
struct TransactionDraft: Equatable {
    var type: TransactionType = .buy
    var portfolioId: Int?
    var asset: Asset?
    var quantity = ""       // nákup, prodej: počet kusů
    var price = ""          // nákup, prodej: cena za kus
    var fee = ""            // nákup, prodej: poplatek brokerovi (nepovinný)
    var amount = ""         // dividenda: hrubá částka, poplatek: částka
    var tax = ""            // dividenda: sražená daň (nepovinná)
    var currency = "CZK"
    var tradeDate = DateOnly.today
    var note = ""           // poplatek: popis, např. „Konverze měny“

    // Předvyplní formulář z uložené transakce (oprava).
    init(transaction: Transaction, asset: Asset?) {
        type = transaction.type
        portfolioId = transaction.portfolioId
        self.asset = asset
        currency = transaction.currency
        tradeDate = transaction.tradeDate
        note = transaction.note ?? ""
        switch transaction.type {
        case .buy, .sell:
            quantity = DecimalInput.text(transaction.quantity)
            price = DecimalInput.text(transaction.pricePerUnit)
            fee = transaction.fee == 0 ? "" : DecimalInput.text(transaction.fee)
        case .dividend:
            amount = DecimalInput.text(transaction.pricePerUnit)
            tax = transaction.fee == 0 ? "" : DecimalInput.text(transaction.fee)
        case .fee:
            amount = DecimalInput.text(transaction.fee)
        }
    }

    // Prázdný formulář pro novou transakci.
    init(portfolioId: Int?, asset: Asset? = nil) {
        self.portfolioId = portfolioId
        self.asset = asset
        if let asset {
            currency = asset.currency
        }
    }

    // Celková částka podle typu, jakmile jsou čísla vyplněná (pro řádek Celkem),
    // jinak nil. Nákup kusy × cena + poplatek, prodej kusy × cena − poplatek,
    // dividenda částka − daň, poplatek částka.
    var total: Decimal? {
        switch type {
        case .buy, .sell:
            guard let quantity = DecimalInput.parse(quantity), let price = DecimalInput.parse(price) else {
                return nil
            }
            let fee = optionalNumber(fee) ?? 0
            return type == .buy ? quantity * price + fee : quantity * price - fee
        case .dividend:
            guard let amount = DecimalInput.parse(amount) else { return nil }
            return amount - (optionalNumber(tax) ?? 0)
        case .fee:
            return DecimalInput.parse(amount)
        }
    }

    // Zkontroluje údaje. Když je něco špatně, vyhodí TransactionDraftError s českou hláškou.
    func validated() throws -> TransactionInput {
        guard let portfolioId else {
            throw TransactionDraftError("Vyberte účet.")
        }
        if type.requiresAsset && asset == nil {
            throw TransactionDraftError("Vyberte aktivum.")
        }
        if tradeDate > DateOnly.today {
            throw TransactionDraftError("Datum obchodu nesmí být v budoucnosti.")
        }

        // Poznámka zůstane i u ostatních typů (může přijít z importu výpisu).
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        // Limit sloupce note varchar(255). Znaky se počítají jako v databázi
        // (unicodeScalars, viz PortfolioService.validationError).
        if trimmedNote.unicodeScalars.count > 255 {
            throw TransactionDraftError("Popis může mít nejvýš 255 znaků.")
        }
        var input = TransactionInput(portfolioId: portfolioId, assetId: asset?.id, type: type,
                                     quantity: 0, pricePerUnit: 0, fee: 0, currency: currency,
                                     tradeDate: tradeDate, note: trimmedNote.isEmpty ? nil : trimmedNote)

        switch type {
        case .buy, .sell:
            input.quantity = try positiveNumber(quantity, field: "počet kusů", column: .quantity)
            input.pricePerUnit = try positiveNumber(price, field: "cenu za kus", column: .price)
            input.fee = try optionalNumberOrError(fee, field: "Poplatek", column: .fee)
        case .dividend:
            // Hrubá částka se ukládá jako cena za kus, sražená daň jako poplatek.
            let gross = try positiveNumber(amount, field: "částku dividendy", column: .price)
            let withheld = try optionalNumberOrError(tax, field: "Sražená daň", column: .fee)
            guard withheld <= gross else {
                throw TransactionDraftError("Sražená daň nemůže být vyšší než dividenda.")
            }
            input.quantity = 1
            input.pricePerUnit = gross
            input.fee = withheld
        case .fee:
            input.fee = try positiveNumber(amount, field: "částku poplatku", column: .fee)
        }
        return input
    }

    // MARK: - Čísla

    // Rozměry číselných sloupců tabulky transaction (viz 001_vychozi_struktura.sql):
    // precision = číslic celkem, scale = z toho za desetinnou čárkou.
    struct NumericColumn {
        let precision: Int
        let scale: Int

        static let quantity = NumericColumn(precision: 24, scale: 8)  // quantity numeric(24,8)
        static let price = NumericColumn(precision: 18, scale: 8)     // price_per_unit numeric(18,8)
        static let fee = NumericColumn(precision: 18, scale: 6)       // fee numeric(18,6)
    }

    // Povinné kladné číslo, které se vejde do sloupce. field je ve 4. pádě („Zadejte počet kusů…“).
    private func positiveNumber(_ text: String, field: String, column: NumericColumn) throws -> Decimal {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw TransactionDraftError("Zadejte \(field).")
        }
        guard let value = DecimalInput.parse(text) else {
            throw TransactionDraftError("Zadejte \(field) jako číslo, třeba 12,5.")
        }
        guard value > 0 else {
            throw TransactionDraftError("Zadejte \(field) větší než nula.")
        }
        switch DecimalInput.sizeProblem(value, precision: column.precision, scale: column.scale) {
        case .tooManyDecimals:
            throw TransactionDraftError("Zadejte \(field) s nejvýš \(column.scale) desetinnými místy.")
        case .tooLarge:
            throw TransactionDraftError("Zadejte menší \(field).")
        case nil:
            return value
        }
    }

    // Nepovinné číslo: prázdné pole je 0, jinak musí jít o číslo, které se vejde do sloupce.
    // field je v 1. pádě („Poplatek musí být…“).
    private func optionalNumberOrError(_ text: String, field: String, column: NumericColumn) throws -> Decimal {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return 0 }
        guard let value = DecimalInput.parse(text) else {
            throw TransactionDraftError("\(field) musí být číslo, třeba 1,5.")
        }
        switch DecimalInput.sizeProblem(value, precision: column.precision, scale: column.scale) {
        case .tooManyDecimals:
            throw TransactionDraftError("\(field) může mít nejvýš \(column.scale) desetinných míst.")
        case .tooLarge:
            throw TransactionDraftError("\(field) má příliš mnoho číslic.")
        case nil:
            return value
        }
    }

    // Nepovinné číslo pro průběžný součet: prázdné nebo neplatné pole je nil.
    private func optionalNumber(_ text: String) -> Decimal? {
        DecimalInput.parse(text)
    }
}

// Chyba ve formuláři transakce s českou hláškou pro uživatele.
struct TransactionDraftError: LocalizedError, Equatable {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    var errorDescription: String? { message }
}
