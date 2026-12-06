import Foundation

// Výpočty pro graf 1D – průběh ceny aktiva a hodnoty portfolia během posledního
// obchodního dne. Ceny během dne ukládá server po 15 minutách (tabulka price_intraday):
// u akcií jen dobu obchodování, u kryptoměn posledních 24 hodin.
enum IntradayChart {

    // MARK: - Graf aktiva

    // Body grafu aktiva v korunách: cena × kurz ČNB ze dne té ceny. Okamžik, pro který
    // kurz chybí, se vynechá.
    static func points(prices: [IntradayPoint], currency: String, converter: CurrencyConverter) -> [ValuePoint] {
        prices.compactMap { price in
            guard let czk = converter.czk(price.price, currency: currency, on: DateOnly.day(of: price.time)) else {
                return nil
            }
            return ValuePoint(date: price.time, value: czk)
        }
    }

    // MARK: - Graf portfolia

    // Hodnota portfolia během posledního obchodního dne a zisk za ten den (Přehled).
    //
    // Pro každý okamžik grafu se vezme poslední známá cena každého aktiva, protože burzy
    // mají různou otevírací dobu a kryptoměny se obchodují nepřetržitě, a množství
    // z transakcí do toho dne. Poslední bod počítá s posledními denními cenami (stejně
    // jako celková hodnota nad grafem), takže jí přesně odpovídá.
    // Zisk se počítá stejně jako u ostatních období, bez peněz vložených do nákupů.
    //
    // intraday: ceny během dne aktiv uživatele, latest: poslední denní ceny,
    // history: starší denní ceny (od nejstarší). Vrátí nil, když žádné držené aktivum
    // ceny během dne nemá.
    static func performance(transactions: [Transaction], assets: [Int: Asset],
                            latest: [Int: PricePoint], history: [Int: [PricePoint]],
                            intraday: [Int: [IntradayPoint]],
                            converter: CurrencyConverter) -> (performance: PeriodPerformance, step: ColumnStep)? {
        // Graf řídí jen aktiva, která uživatel teď drží (prodaná už v hodnotě nejsou).
        let current = summary(through: .distantFuture, transactions: transactions, assets: assets,
                              prices: latest, converter: converter)
        let heldIds = Set(current.positions.filter { $0.quantity > 0 }.map(\.asset.id))
        let heldIntraday = intraday.filter { heldIds.contains($0.key) && !$0.value.isEmpty }
        guard let range = window(for: heldIntraday) else { return nil }
        let timeline = moments(from: range.start, to: range.end)
        guard timeline.dates.count >= 2 else { return nil }

        // Cena každého aktiva před začátkem jeho posledního obchodního dne: denní cena
        // z předchozího dne (spočítá se jednou, ne pro každý okamžik zvlášť).
        var previousClose: [Int: PricePoint] = [:]
        for (assetId, points) in heldIntraday {
            guard let first = points.first,
                  let dayBefore = DateOnly.calendar.date(byAdding: .day, value: -1,
                                                          to: DateOnly.day(of: first.time)) else { continue }
            previousClose[assetId] = PortfolioHistory.prices(on: dayBefore, latest: latest, history: history,
                                                             transactions: transactions, assets: assets)[assetId]
        }

        let lastIndex = timeline.dates.count - 1
        let summaries = timeline.dates.enumerated().map { index, moment in
            if index == lastIndex {
                // Poslední bod = celková hodnota nad grafem (stejné ceny i transakce).
                return current
            }
            let momentPrices = prices(at: moment, latest: latest, history: history, intraday: heldIntraday,
                                      previousClose: previousClose, transactions: transactions, assets: assets)
            return summary(through: DateOnly.day(of: moment), transactions: transactions, assets: assets,
                           prices: momentPrices, converter: converter)
        }

        let points = zip(timeline.dates, summaries).map { ValuePoint(date: $0, value: $1.value) }
        let start = summaries[0]
        let profit = current.totalProfit - start.totalProfit
        // Nákupy po dni začátku grafu (stejně jako zisk za jiná období na Přehledu).
        let invested = PortfolioHistory.investedMoney(after: DateOnly.day(of: timeline.dates[0]), through: .distantFuture,
                                                      transactions: transactions, converter: converter)
        let base = start.value + invested
        let performance = PeriodPerformance(points: points, profit: profit, percent: base > 0 ? profit / base : nil)
        return (performance, .minutes(timeline.stepMinutes))
    }

    // Úsek, který graf portfolia ukáže. Konec je nejnovější cena během dne ze všech aktiv.
    // Začátek je první cena posledního obchodního dne, který začal nejdřív, ale nejvýš
    // 24 hodin před koncem (kryptoměny mají ceny za celých 24 hodin, akcie jen za dobu
    // obchodování). Příklad: akcie z USA a z Frankfurtu v neděli – graf ukáže pátek od
    // otevření Frankfurtu do zavření burzy v New Yorku.
    static func window(for intraday: [Int: [IntradayPoint]]) -> (start: Date, end: Date)? {
        let firstTimes = intraday.values.compactMap { $0.first?.time }
        let lastTimes = intraday.values.compactMap { $0.last?.time }
        guard let earliest = firstTimes.min(), let end = lastTimes.max() else { return nil }
        return (max(earliest, end.addingTimeInterval(-24 * 60 * 60)), end)
    }

    // Okamžiky grafu portfolia od začátku do konce úseku. Krok je čtvrthodina, u delšího
    // úseku půlhodina nebo hodina, aby sloupců grafu nebylo víc než 33. Okamžiky jsou
    // v celé čtvrthodiny (půlhodiny, hodiny), poslední okamžik je vždy konec úseku.
    static func moments(from start: Date, to end: Date) -> (stepMinutes: Int, dates: [Date]) {
        let hours = end.timeIntervalSince(start) / 3600
        let stepMinutes = hours <= 8 ? 15 : (hours <= 16 ? 30 : 60)
        let step = TimeInterval(stepMinutes * 60)
        // První celý krok nejdřív v okamžiku začátku (14:30 → 14:30, 14:37 → 14:45).
        var moment = Date(timeIntervalSince1970: (start.timeIntervalSince1970 / step).rounded(.up) * step)
        var dates: [Date] = []
        while moment < end {
            dates.append(moment)
            moment += step
        }
        dates.append(end)
        return (stepMinutes, dates)
    }

    // Cena každého aktiva v daném okamžiku:
    //   - aktivum s cenami během dne: poslední cena nejpozději v tom okamžiku; před
    //     začátkem jeho posledního obchodního dne (burza ještě neotevřela) denní cena
    //     z předchozího dne (previousClose),
    //   - ostatní aktiva (třeba fond bez cen během dne): denní cena z toho dne.
    // Den ceny je den okamžiku – podle něj se hledá kurz ČNB.
    static func prices(at moment: Date, latest: [Int: PricePoint], history: [Int: [PricePoint]],
                       intraday: [Int: [IntradayPoint]], previousClose: [Int: PricePoint],
                       transactions: [Transaction], assets: [Int: Asset]) -> [Int: PricePoint] {
        var prices = PortfolioHistory.prices(on: DateOnly.day(of: moment), latest: latest, history: history,
                                             transactions: transactions, assets: assets)
        // Jen aktiva s poslední cenou, stejně jako u denních grafů (jinak by graf bez důvodu skákal).
        for (assetId, points) in intraday where latest[assetId] != nil {
            if let point = points.last(where: { $0.time <= moment }) {
                prices[assetId] = PricePoint(assetId: assetId, priceDate: DateOnly.day(of: point.time),
                                             closePrice: point.price)
            } else if let close = previousClose[assetId] {
                prices[assetId] = close
            }
        }
        return prices
    }

    // Souhrn všech účtů s danými cenami a s transakcemi do daného dne včetně. Každý účet
    // se počítá zvlášť (průměrná cena platí v jednom účtu) a pak se sečtou.
    private static func summary(through day: Date, transactions: [Transaction], assets: [Int: Asset],
                                prices: [Int: PricePoint], converter: CurrencyConverter) -> PortfolioSummary {
        let done = transactions.filter { $0.tradeDate <= day }
        let summaries = PositionCalculator.summaries(transactions: done, assets: assets, prices: prices,
                                                     converter: converter)
        return PositionCalculator.combined(Array(summaries.values))
    }
}
