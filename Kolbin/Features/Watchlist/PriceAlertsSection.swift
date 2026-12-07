import SwiftUI

// Část Upozornění v záložce Sledované podle Figmy (funkce 10): vysvětlení nahoře,
// karty nesplněných upozornění s vypínačem a pruhem, kolik chybí do cílové ceny,
// a karta Naposledy splněné.
//
// Vypínač upozornění vypne nebo znovu zapne, podržením karty se upozornění smaže.
// Klepnutí na firmu otevře Detail aktiva. Nové upozornění přidá + nahoře nebo
// tlačítko Upozornění v Detailu aktiva.
struct PriceAlertsSection: View {
    // Ceny aktiv s upozorněním – načítá je WatchlistView spolu s cenami sledovaných firem.
    let prices: WatchlistPrices

    @Environment(PriceAlertService.self) private var service
    @Environment(\.locale) private var locale
    // Velikost textu nastavená v telefonu (Dynamic Type).
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    // Vypínače, jejichž změna se právě ukládá (id upozornění → nová poloha). Vypínač
    // se díky tomu přepne hned a nečeká na odpověď serveru.
    @State private var switching: [Int: Bool] = [:]
    // Upozornění, u kterého se čeká na potvrzení smazání.
    @State private var alertToDelete: PriceAlert?
    // Chyba při vypnutí, zapnutí nebo smazání.
    @State private var actionError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Když uživatel notifikace zakázal, vysvětlení „přijde i při zavřené aplikaci“
            // by neplatilo. Místo něj se ukáže, jak notifikace povolit.
            if service.areNotificationsDenied {
                NotificationsDeniedBanner()
            } else {
                PriceAlertInfoBanner()
            }

            if service.hasLoaded {
                alertList
            } else if let loadError = service.loadError {
                Card {
                    Text(loadError)
                        .textStyle(.textRegular)
                        .foregroundStyle(Color(.textSecondary))
                    Button("Zkusit znovu") {
                        Task { await service.load() }
                    }
                    .buttonStyle(AppButtonStyle(.secondary, isCompact: true))
                }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 120)
            }
        }
        .alert("Smazat upozornění?", isPresented: isConfirmingDelete, presenting: alertToDelete) { alert in
            Button("Smazat", role: .destructive) {
                delete(alert)
            }
            Button("Zrušit", role: .cancel) {}
        } message: { alert in
            Text("Upozornění na \(assetName(of: alert)) se smaže.")
        }
        .alert("Upozornění se nepodařilo změnit", isPresented: isShowingActionError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(actionError ?? "")
        }
    }

    // Karty nesplněných upozornění a karta Naposledy splněné, nebo text, že žádná nejsou.
    @ViewBuilder private var alertList: some View {
        let pending = service.pendingAlerts
        let triggered = service.triggeredAlerts
        if pending.isEmpty && triggered.isEmpty {
            Card {
                Text("Zatím nemáte žádná upozornění. Nastavíte je tlačítkem + nahoře nebo tlačítkem Upozornění v detailu aktiva.")
                    .textStyle(.textRegular)
                    .foregroundStyle(Color(.textSecondary))
            }
        } else {
            ForEach(pending) { alert in
                alertCard(alert)
            }
            if !triggered.isEmpty {
                triggeredCard(triggered)
            }
        }
    }

    // MARK: - Karta upozornění

    // Firma s podmínkou a vypínačem, pruh a pod ním aktuální cena a kolik chybí.
    // Vypnuté upozornění je celé zesvětlené, kromě vypínače.
    private func alertCard(_ alert: PriceAlert) -> some View {
        let isOn = switching[alert.id] ?? alert.isActive
        let price = currentPrice(of: alert)
        return Card(spacing: 12) {
            HStack(spacing: 12) {
                assetLink(for: alert) {
                    HStack(spacing: 12) {
                        AssetLogo(ticker: service.assets[alert.assetId]?.displaySymbol ?? "?")
                        // Název se při nedostatku místa zkrátí, podmínka s cílovou cenou
                        // se raději zalomí, aby byla cena vidět celá.
                        VStack(alignment: .leading, spacing: 2) {
                            Text(assetName(of: alert))
                                .textStyle(.textBold)
                                .foregroundStyle(Color(.textPrimary))
                                .lineLimit(1)
                            Text("\(alert.direction.conditionTitle) \(targetText(of: alert))")
                                .textStyle(.descriptionRegular)
                                .foregroundStyle(Color(.textSecondary))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .opacity(isOn ? 1 : 0.5)

                SwitchToggle(title: "Upozornění na \(assetName(of: alert))", isOn: Binding(
                    get: { isOn },
                    set: { setActive(alert, isActive: $0) }
                ))
            }

            Group {
                AlertProgressBar(progress: price.map { PriceAlertCheck.progress(target: alert.targetPrice, price: $0) } ?? 0,
                                 isActive: isOn)
                sideBySideLayout {
                    if let price {
                        Text("Aktuálně \(PriceAlertCheck.priceText(price, currency: alert.currency, locale: locale))")
                    } else {
                        Text("Cenu zatím nemáme")
                    }
                    if !isLargeText {
                        Spacer(minLength: 8)
                    }
                    remainingText(alert, isOn: isOn, price: price)
                }
                .textStyle(.descriptionRegular)
                .foregroundStyle(Color(.textSecondary))
                .lineLimit(isLargeText ? nil : 1)
                // VoiceOver přečte řádek najednou: „Aktuálně 4 152 Kč, chybí 3,6 %“.
                .accessibilityElement(children: .combine)
            }
            .opacity(isOn ? 1 : 0.5)
        }
        // Menu po podržení prstu na kartě.
        .contextMenu {
            Button("Smazat upozornění", systemImage: "trash", role: .destructive) {
                alertToDelete = alert
            }
        }
    }

    // „chybí 3,6 %“, u vypnutého upozornění „vypnuto“.
    @ViewBuilder private func remainingText(_ alert: PriceAlert, isOn: Bool, price: Decimal?) -> some View {
        if !isOn {
            Text("vypnuto")
                .textStyle(.descriptionBold)
                .foregroundStyle(Color(.textTertiary))
        } else if let price {
            let remaining = PriceAlertCheck.remaining(alert.direction, target: alert.targetPrice, price: price)
            if remaining > 0 {
                Text("chybí \(remaining.formatted(.percent.precision(.fractionLength(1)).locale(locale)))")
                    .textStyle(.descriptionBold)
                    .foregroundStyle(Color(.textBrand))
            } else {
                // Cena cíle dosáhla, upozornění se splní při nejbližší kontrole.
                Text("cíl dosažen")
                    .textStyle(.descriptionBold)
                    .foregroundStyle(Color(.statusPositive))
            }
        }
    }

    // MARK: - Naposledy splněné

    // Splněná upozornění, naposledy splněné nahoře: „Pod 6 000 Kč · splněno 9. 12.“
    private func triggeredCard(_ alerts: [PriceAlert]) -> some View {
        Card(padding: 0, spacing: 0) {
            Text("Naposledy splněné")
                .textStyle(.textBold)
                .foregroundStyle(Color(.textSecondary))
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .accessibilityAddTraits(.isHeader)

            ForEach(alerts) { alert in
                assetLink(for: alert) {
                    HStack(spacing: 12) {
                        AssetLogo(ticker: service.assets[alert.assetId]?.displaySymbol ?? "?")
                        sideBySideLayout {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(assetName(of: alert))
                                    .textStyle(.textBold)
                                    .foregroundStyle(Color(.textPrimary))
                                    .lineLimit(1)
                                Text(triggeredDetail(of: alert))
                                    .textStyle(.descriptionRegular)
                                    .foregroundStyle(Color(.textSecondary))
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Badge("Splněno", kind: .positive, icon: "checkmark")
                                .fixedSize()
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .contextMenu {
                    Button("Smazat upozornění", systemImage: "trash", role: .destructive) {
                        alertToDelete = alert
                    }
                }

                if alert.id != alerts.last?.id {
                    RowDivider(leading: 72)
                }
            }
        }
    }

    // „Pod 6 000 Kč · splněno 9. 12.“ Den splnění podle zóny telefonu.
    private func triggeredDetail(of alert: PriceAlert) -> String {
        var text = "\(alert.direction.shortTitle) \(targetText(of: alert))"
        if let triggeredAt = alert.triggeredAt {
            text += " · splněno \(DateOnly.dayAndMonth(DateOnly.day(of: triggeredAt), locale: locale))"
        }
        return text
    }

    // MARK: - Pomocné

    // Největší velikosti textu (pro zrakově postižené).
    private var isLargeText: Bool {
        dynamicTypeSize.isAccessibilitySize
    }

    // Dvě části vedle sebe (aktuální cena a „chybí 3,6 %“, text a štítek Splněno).
    // Při největším písmu by se vedle sebe nevešly a ořízly by se, proto jsou pod sebou.
    private var sideBySideLayout: AnyLayout {
        isLargeText
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
    }

    // Odkaz na Detail aktiva. Bez aktiva (nemělo by nastat) jen obsah bez odkazu.
    @ViewBuilder private func assetLink<Label: View>(for alert: PriceAlert,
                                                     @ViewBuilder label: () -> Label) -> some View {
        if let asset = service.assets[alert.assetId] {
            NavigationLink(value: asset) {
                label()
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableButtonStyle())
        } else {
            label()
        }
    }

    private func assetName(of alert: PriceAlert) -> String {
        service.assets[alert.assetId]?.name ?? "neznámé aktivum"
    }

    // Cílová cena v měně upozornění: „4 300 Kč“, „90 000 USD“.
    private func targetText(of alert: PriceAlert) -> String {
        PriceAlertCheck.priceText(alert.targetPrice, currency: alert.currency, locale: locale)
    }

    // Poslední cena aktiva v měně upozornění (u korun přepočtená kurzem ČNB).
    private func currentPrice(of alert: PriceAlert) -> Decimal? {
        guard let asset = service.assets[alert.assetId], let latest = prices.latest[alert.assetId] else { return nil }
        return PriceAlertCheck.price(of: latest, assetCurrency: asset.currency, in: alert.currency,
                                     converter: prices.converter)
    }

    // MARK: - Změny

    private func setActive(_ alert: PriceAlert, isActive: Bool) {
        switching[alert.id] = isActive
        Task {
            do {
                try await service.setActive(alert, isActive: isActive)
                // Znovu zapnuté upozornění, jehož cena už cíle dosáhla, se splní hned.
                if isActive {
                    await service.check(prices: prices)
                }
            } catch {
                actionError = error.localizedDescription
            }
            switching[alert.id] = nil
        }
    }

    private func delete(_ alert: PriceAlert) {
        Task {
            do {
                try await service.delete(alert)
            } catch {
                actionError = error.localizedDescription
            }
        }
    }

    // MARK: - Okna s chybou a potvrzením

    private var isConfirmingDelete: Binding<Bool> {
        Binding(
            get: { alertToDelete != nil },
            set: { isShowing in
                if !isShowing {
                    alertToDelete = nil
                }
            }
        )
    }

    private var isShowingActionError: Binding<Bool> {
        Binding(
            get: { actionError != nil },
            set: { isShowing in
                if !isShowing {
                    actionError = nil
                }
            }
        )
    }
}

// Pruh, jak blízko je cena cíli (0 = daleko, 1 = cíl). Vypnuté upozornění má pruh šedý.
private struct AlertProgressBar: View {
    let progress: Double
    let isActive: Bool

    var body: some View {
        // GeometryReader zjistí šířku karty, z ní se spočítá délka plné části pruhu.
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color(.bgSurface2))
                Capsule()
                    .fill(isActive ? Color(.chart2) : Color(.bgSurface3))
                    .frame(width: geometry.size.width * min(max(progress, 0), 1))
            }
        }
        .frame(height: 6)
        // Kolik chybí, přečte VoiceOver z textu pod pruhem.
        .accessibilityHidden(true)
    }
}

// Modrý pruh s vysvětlením: kdy notifikace přijde a že se splněné upozornění
// neopakuje. Je nahoře v části Upozornění i v okně Nové upozornění.
struct PriceAlertInfoBanner: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "bell")
                .iconFont(size: 20, weight: .regular)
                .accessibilityHidden(true)
            Text("Notifikace přijde i při zavřené aplikaci. Splněné upozornění se už nezopakuje.")
                .textStyle(.descriptionRegular)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(Color(.textBrand))
        .padding(16)
        .background(Color(.bgBrandSoft), in: RoundedRectangle(cornerRadius: 16))
    }
}

// Oranžový pruh, když uživatel notifikace zakázal: upozornění se pak splní jen
// v aplikaci. Tlačítko otevře nastavení notifikací aplikace v Nastavení iOS.
private struct NotificationsDeniedBanner: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "bell.slash")
                .iconFont(size: 20, weight: .regular)
                .foregroundStyle(Color(.statusWarning))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text("Notifikace jsou vypnuté. Splněné upozornění uvidíte jen tady v aplikaci.")
                    .textStyle(.descriptionRegular)
                    .foregroundStyle(Color(.textPrimary))
                Button("Otevřít Nastavení") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                        openURL(url)
                    }
                }
                .textStyle(.descriptionBold)
                .foregroundStyle(Color(.textBrand))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background(Color(.statusWarningSoft), in: RoundedRectangle(cornerRadius: 16))
    }
}

#Preview("Upozornění") {
    NavigationStack {
        ScrollView {
            PriceAlertsSection(prices: WatchlistPrices(
                latest: Dictionary(grouping: SampleData.prices, by: \.assetId).compactMapValues(\.last),
                converter: CurrencyConverter(rates: SampleData.rates)))
                .padding()
        }
        .background(Color(.bgCanvas))
    }
    .environment(PriceAlertService(alerts: SampleData.priceAlerts, assets: SampleData.assets))
    .environment(\.locale, Locale(identifier: "cs_CZ"))
}

#Preview("Bez upozornění · tmavý") {
    ScrollView {
        PriceAlertsSection(prices: WatchlistPrices())
            .padding()
    }
    .background(Color(.bgCanvas))
    .environment(PriceAlertService(alerts: [], assets: []))
    .preferredColorScheme(.dark)
}
