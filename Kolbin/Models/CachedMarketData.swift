import Foundation
import SwiftData

// Kopie tržních dat v telefonu (SwiftData). Telefon si drží ceny (denní i ceny během
// dne pro graf 1D) a kurzy jen pro aktiva a měny uživatele, aby se obrazovky ukázaly
// hned a bez sítě. Při odhlášení se kopie smaže (MarketDataCache.deleteAll).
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

// Cena aktiva během dne (kopie řádku tabulky price_intraday, graf 1D).
@Model
final class CachedIntradayPrice {
    var assetId: Int
    var priceTime: Date          // okamžik, ke kterému cena platí
    var priceText: String        // cena jako text

    init(point: IntradayPoint) {
        self.assetId = point.assetId
        self.priceTime = point.time
        self.priceText = point.price.description
    }

    var point: IntradayPoint {
        IntradayPoint(assetId: assetId, time: priceTime, price: decimal(from: priceText))
    }
}

// Odkud kam má telefon úplnou historii cen jednoho aktiva (pro grafy na Přehledu).
// Je ve stejném skladu jako ceny: když iOS sklad smaže, zmizí oba záznamy najednou
// a historie se stáhne znovu.
@Model
final class CachedHistoryRange {
    var assetId: Int
    var fromDate: Date    // první den, od kterého se historie stahovala
    var untilDate: Date   // do kterého dne je historie bez mezer

    init(assetId: Int, range: HistoryRange) {
        self.assetId = assetId
        self.fromDate = range.from
        self.untilDate = range.until
    }

    var range: HistoryRange {
        HistoryRange(from: fromDate, until: untilDate)
    }
}

// Rozsah dní, pro které má telefon historii cen aktiva bez mezer.
struct HistoryRange: Equatable {
    var from: Date
    var until: Date
}

// Text „232.15“ → Decimal. Decimal.description píše vždy desetinnou tečku,
// proto se čte s pevným nastavením en_US_POSIX (ne podle jazyka telefonu).
private func decimal(from text: String) -> Decimal {
    Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) ?? 0
}
