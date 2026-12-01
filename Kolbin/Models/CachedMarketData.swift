import Foundation
import SwiftData

// Kopie tržních dat v telefonu (SwiftData). Telefon si drží ceny a kurzy jen pro
// aktiva a měny uživatele, aby se obrazovky ukázaly hned a bez sítě. Při odhlášení
// se kopie smaže (MarketDataCache.deleteAll).
//
// Peníze se ukládají jako text („232.15“), ne jako Decimal: SwiftData by Decimal
// v databázi telefonu uložila jako desetinné číslo s plovoucí čárkou a hodnota by se
// mohla zkreslit. Převod zpět na Decimal je přesný.

// Denní cena aktiva (kopie řádku tabulky price_history).
@Model
final class CachedPrice {
    var assetId: Int
    var priceDate: Date          // den (DateOnly – půlnoc v UTC)
    var closePriceText: String   // zavírací cena jako text
    var checkedAt: Date          // kdy se telefon na cenu naposledy ptal serveru

    init(assetId: Int, priceDate: Date, closePrice: Decimal, checkedAt: Date) {
        self.assetId = assetId
        self.priceDate = priceDate
        self.closePriceText = closePrice.description
        self.checkedAt = checkedAt
    }

    var pricePoint: PricePoint {
        PricePoint(assetId: assetId, priceDate: priceDate, closePrice: decimal(from: closePriceText))
    }
}

// Kurz ČNB jedné měny v jednom dni (kopie řádku tabulky exchange_rate).
@Model
final class CachedRate {
    var currency: String
    var rateDate: Date
    var rateText: String         // kurz jako text
    var amount: Int              // za kolik jednotek měny kurz platí

    init(currency: String, rateDate: Date, rate: Decimal, amount: Int) {
        self.currency = currency
        self.rateDate = rateDate
        self.rateText = rate.description
        self.amount = amount
    }

    var exchangeRate: ExchangeRate {
        ExchangeRate(currency: currency, rateDate: rateDate, rate: decimal(from: rateText), amount: amount)
    }
}

// Text „232.15“ → Decimal. Decimal.description píše vždy desetinnou tečku,
// proto se čte s pevným nastavením en_US_POSIX (ne podle jazyka telefonu).
private func decimal(from text: String) -> Decimal {
    Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) ?? 0
}
