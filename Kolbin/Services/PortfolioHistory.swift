import Foundation

// Hodnota účtů v jednom dni grafu, v korunách.
struct ValuePoint: Equatable {
    let date: Date
    let value: Decimal
}

// Graf hodnoty a zisk za zvolené období.
struct PeriodPerformance {
    let points: [ValuePoint]   // sloupce grafu od nejstaršího, poslední je dnešek
    let profit: Decimal        // zisk za období v Kč, bez peněz vložených do nákupů
    let percent: Decimal?      // zisk jako podíl (0,124 = 12,4 %), nil když není z čeho počítat
}

// Jak daleko od sebe jsou sloupce grafu. minutes: graf 1D (IntradayChart) po 15, 30
// nebo 60 minutách – hodnota v závorce je počet minut.
enum ColumnStep: Equatable {
    case minutes(Int)
    case day, week, month, quarter, year
}

// Hodnota portfolia v minulosti a zisk za období (Přehled, karty Moje účty).
//
// Hodnota k danému dni = PositionCalculator nad transakcemi do toho dne včetně,
// s cenou každého aktiva platnou v ten den (poslední známá cena nejpozději ten den)
// a kurzem ČNB ze dne té ceny. Dnešní sloupec počítá s posledními cenami, takže
// odpovídá celkové hodnotě nad grafem.
//
// Zisk za období nepočítá peníze vložené do nákupů:
//   zisk = celkový zisk na konci − celkový zisk na začátku,
//   celkový zisk = nerealizovaný + realizovaný + dividendy − poplatky (jako v Detailu účtu).
// Nákup za 20 000 Kč tak zvedne hodnotu v grafu, ale zisk ne. Vychází to stejně jako
// změna hodnoty − peníze vložené do nákupů + peníze z prodejů + dividendy − poplatky.
//   procento = zisk / (hodnota na začátku + peníze vložené do nákupů během období)
enum PortfolioHistory {

    // MARK: - Dny grafu

    // Den, ke kterému se počítá hodnota „na začátku“ období.
    static func startDate(for period: ChartPeriod, firstTrade: Date, today: Date) -> Date {
        switch period {
        case .day: return adding(.day, -1, to: today)     // 1D má vlastní graf (IntradayChart)
        case .month: return adding(.month, -1, to: today)
        case .halfYear: return adding(.month, -6, to: today)
        case .year: return adding(.year, -1, to: today)
        case .all: return adding(.day, -1, to: firstTrade)  // den před prvním obchodem, hodnota 0
        }
    }

    // Dny sloupců grafu od nejstaršího, poslední je vždy dnešek. Kratší období má
    // sloupce po dnech, delší po týdnech, měsících, čtvrtletích nebo letech, takže
    // jich je vždy nejvýš kolem třiceti.
    static func columns(for period: ChartPeriod, firstTrade: Date, today: Date) -> (step: ColumnStep, dates: [Date]) {
        let start = startDate(for: period, firstTrade: firstTrade, today: today)
        switch period {
        case .day:
            return (.day, [today])
        case .month:
            return (.day, days(after: start, through: today))
        case .halfYear:
            return (.week, weeks(after: start, through: today))
        case .year:
            // 12 sloupců: konce posledních 11 měsíců a dnešek.
            return (.month, periodEnds(months: 1, from: adding(.month, -11, to: today), through: today))
        case .all:
            // Podle toho, jak dávno byl první obchod.
            if start >= adding(.month, -1, to: today) {
                return (.day, days(after: start, through: today))
            } else if start >= adding(.month, -6, to: today) {
                return (.week, weeks(after: start, through: today))
            } else if start >= adding(.year, -2, to: today) {
                return (.month, periodEnds(months: 1, from: firstTrade, through: today))
            } else if start >= adding(.year, -6, to: today) {
                return (.quarter, periodEnds(months: 3, from: firstTrade, through: today))
            } else {
                return (.year, periodEnds(months: 12, from: firstTrade, through: today))
            }
        }
    }

    // Dny malého grafu na kartě účtu: po týdnech za poslední rok.
    static func yearWeeks(today: Date) -> [Date] {
        weeks(after: adding(.year, -1, to: today), through: today)
    }

    // Každý den po dni start až do dne end včetně.
    private static func days(after start: Date, through end: Date) -> [Date] {
        var dates: [Date] = []
        var date = adding(.day, 1, to: start)
        while date <= end {
            dates.append(date)
            date = adding(.day, 1, to: date)
        }
        return dates
    }

    // Po týdnech zpátky od dne end, dokud je den po dni start; vrací od nejstaršího.
    private static func weeks(after start: Date, through end: Date) -> [Date] {
        var dates: [Date] = []
        var date = end
        while date > start {
            dates.append(date)
            date = adding(.day, -7, to: date)
        }
        return dates.reversed()
    }

    // Poslední dny měsíců (months 1), čtvrtletí (3) nebo let (12) od toho, ve kterém
    // je den from. Místo konce posledního, ještě neskončeného období je dnešek.
    private static func periodEnds(months: Int, from: Date, through today: Date) -> [Date] {
        let components = DateOnly.calendar.dateComponents([.year, .month], from: from)
        // První měsíc období, ve kterém je from: u čtvrtletí 1, 4, 7, 10, u roku leden.
        let firstMonth = ((components.month ?? 1) - 1) / months * months + 1
        var periodStart = DateOnly.calendar.date(from: DateComponents(year: components.year, month: firstMonth, day: 1))
            ?? from
        var dates: [Date] = []
        while true {
            let nextStart = adding(.month, months, to: periodStart)
            let periodEnd = adding(.day, -1, to: nextStart)
            if periodEnd >= today {
                dates.append(today)
                return dates
            }
            dates.append(periodEnd)
            periodStart = nextStart
        }
    }

    private static func adding(_ component: Calendar.Component, _ value: Int, to date: Date) -> Date {
        DateOnly.calendar.date(byAdding: component, value: value, to: date) ?? date
    }

    // MARK: - Hodnota a zisk

    // Hodnota v každém sloupci grafu a zisk za období od dne start do posledního sloupce.
    // transactions mohou být všech účtů (Přehled), nebo jen jednoho (karta účtu).
    // latest: poslední ceny aktiv, history: starší ceny každého aktiva od nejstarší.
    static func performance(start: Date, columns: [Date], transactions: [Transaction],
                            assets: [Int: Asset], latest: [Int: PricePoint],
                            history: [Int: [PricePoint]], converter: CurrencyConverter) -> PeriodPerformance {
        // Souhrn k jednomu dni se stejnými transakcemi, cenami a kurzy.
        func summaryAt(_ date: Date) -> PortfolioSummary {
            summary(on: date, transactions: transactions, assets: assets, latest: latest,
                    history: history, converter: converter)
        }
        let summaries = columns.map(summaryAt)
        let points = zip(columns, summaries).map { ValuePoint(date: $0, value: $1.value) }

        let startSummary = summaryAt(start)
        let endSummary = summaries.last ?? startSummary
        let profit = endSummary.totalProfit - startSummary.totalProfit
        let invested = investedMoney(after: start, through: columns.last ?? start,
                                     transactions: transactions, converter: converter)
        let base = startSummary.value + invested
        return PeriodPerformance(points: points, profit: profit, percent: base > 0 ? profit / base : nil)
    }

    // Souhrn účtů k danému dni: transakce do toho dne včetně a ceny platné ten den.
    // Každý účet se počítá zvlášť (průměrná cena platí v jednom účtu) a pak se sečtou.
    static func summary(on date: Date, transactions: [Transaction], assets: [Int: Asset],
                        latest: [Int: PricePoint], history: [Int: [PricePoint]],
                        converter: CurrencyConverter) -> PortfolioSummary {
        let done = transactions.filter { $0.tradeDate <= date }
        let pricesOnDate = prices(on: date, latest: latest, history: history, transactions: done, assets: assets)
        let summaries = PositionCalculator.summaries(transactions: done, assets: assets,
                                                     prices: pricesOnDate, converter: converter)
        return PositionCalculator.combined(Array(summaries.values))
    }

    // Cena každého aktiva platná v daný den: poslední cena nejpozději ten den.
    // Oceňují se jen aktiva, která mají poslední cenu – jinak by v minulosti byla
    // v hodnotě a dnes ne a graf by bez důvodu spadl. Když starší cena v historii chybí
    // (server ji nemá), vezme se cena z posledního nákupu nebo prodeje do toho dne,
    // aby hodnota v grafu nespadla na nulu.
    static func prices(on date: Date, latest: [Int: PricePoint], history: [Int: [PricePoint]],
                       transactions: [Transaction], assets: [Int: Asset]) -> [Int: PricePoint] {
        var prices: [Int: PricePoint] = [:]
        for (assetId, latestPrice) in latest {
            if latestPrice.priceDate <= date {
                prices[assetId] = latestPrice
            } else if let price = history[assetId]?.last(where: { $0.priceDate <= date }) {
                // Historie je od nejstarší ceny, hledá se od konce.
                prices[assetId] = price
            } else if let trade = lastTrade(of: assetId, through: date, transactions: transactions),
                      trade.currency == assets[assetId]?.currency {
                // Cena z obchodu jen ve stejné měně, v jaké se aktivum oceňuje.
                prices[assetId] = PricePoint(assetId: assetId, priceDate: trade.tradeDate,
                                             closePrice: trade.pricePerUnit)
            }
        }
        return prices
    }

    // Poslední nákup nebo prodej aktiva nejpozději v daný den.
    private static func lastTrade(of assetId: Int, through date: Date, transactions: [Transaction]) -> Transaction? {
        transactions
            .filter { $0.assetId == assetId && ($0.type == .buy || $0.type == .sell) && $0.tradeDate <= date }
            .max { ($0.tradeDate, $0.id) < ($1.tradeDate, $1.id) }
    }

    // Peníze vložené do nákupů po dni start až do dne end včetně, v Kč kurzem ze dne
    // obchodu (kusy × cena + poplatek). Nákup bez kurzu se nepočítá – chybí i v hodnotě.
    static func investedMoney(after start: Date, through end: Date, transactions: [Transaction],
                              converter: CurrencyConverter) -> Decimal {
        var total: Decimal = 0
        for transaction in transactions where transaction.type == .buy
            && transaction.tradeDate > start && transaction.tradeDate <= end {
            let cost = transaction.quantity * transaction.pricePerUnit + transaction.fee
            total += converter.czk(cost, currency: transaction.currency, on: transaction.tradeDate) ?? 0
        }
        return total
    }

    // MARK: - Změna za den

    // Změna ceny aktiva za poslední obchodní den: poslední cena proti předchozí v historii
    // (0,032 = 3,2 %). nil, když předchozí cena chybí.
    static func dailyChange(latest: PricePoint, history: [PricePoint]) -> Decimal? {
        guard let previous = history.last(where: { $0.priceDate < latest.priceDate }),
              previous.closePrice > 0 else { return nil }
        return (latest.closePrice - previous.closePrice) / previous.closePrice
    }
}
