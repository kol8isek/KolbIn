import SwiftUI

// Katalog design systému: barvy, písmo a všechny komponenty z Figmy na jednom místě.
// Slouží k náhledu v Xcode (Canvas), v aplikaci se nezobrazuje.
// Náhled je dole dvakrát – ve světlém a v tmavém režimu.
struct ComponentCatalog: View {
    // Stav ukázkových prvků, aby šly v náhledu vyzkoušet.
    @State private var selectedChip = "Vše"
    @State private var period: ChartPeriod = .month
    @State private var brandPeriod: ChartPeriod = .year
    @State private var watchlistSection: WatchlistSection = .lists
    @State private var email = "jan.novak@email.cz"
    @State private var password = "heslo1234"
    @State private var quantity = "12"
    @State private var brokerId: Int? = 1
    @State private var faceID = true
    @State private var pricesChanged = false   // ukázka protočení čísel v řádcích aktiv

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                header
                colors
                typography
                buttons
                chips
                periods
                badges
                assetRows
                fields
                settingsRows
                logos
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.vertical, 24)
        }
        .background(Color(.bgCanvas))
    }

    // MARK: - Záhlaví

    private var header: some View {
        HStack(spacing: 12) {
            AppLogo(size: 40)
            Text("Design systém")
                .textStyle(.heading1)
                .foregroundStyle(Color(.textPrimary))
        }
    }

    // MARK: - Barvy

    // Tokeny z Design/design-system.md a jejich Color Sety v Assets.xcassets.
    private let colorTokens: [(name: String, color: ColorResource)] = [
        ("bg/canvas", .bgCanvas), ("bg/surface", .bgSurface), ("bg/surface-2", .bgSurface2),
        ("bg/surface-3", .bgSurface3), ("bg/brand", .bgBrand), ("bg/brand-soft", .bgBrandSoft),
        ("text/primary", .textPrimary), ("text/secondary", .textSecondary), ("text/tertiary", .textTertiary),
        ("text/brand", .textBrand), ("text/on-brand", .textOnBrand), ("border/subtle", .borderSubtle),
        ("border/strong", .borderStrong), ("button/primary", .buttonPrimary), ("button/on-primary", .buttonOnPrimary),
        ("button/secondary", .buttonSecondary), ("button/on-secondary", .buttonOnSecondary),
        ("status/positive", .statusPositive), ("status/positive-soft", .statusPositiveSoft),
        ("status/negative", .statusNegative), ("status/negative-soft", .statusNegativeSoft),
        ("status/warning", .statusWarning), ("status/warning-soft", .statusWarningSoft),
        ("chart/1", .chart1), ("chart/2", .chart2), ("chart/3", .chart3), ("chart/4", .chart4),
    ]

    private var colors: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Barvy")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12)], spacing: 12) {
                ForEach(colorTokens.indices, id: \.self) { index in
                    VStack(alignment: .leading, spacing: 6) {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color(colorTokens[index].color))
                            .frame(height: 44)
                            .overlay {
                                RoundedRectangle(cornerRadius: 12)
                                    .strokeBorder(Color(.borderSubtle), lineWidth: 1)
                            }
                        Text(colorTokens[index].name)
                            .textStyle(.smallRegular)
                            .foregroundStyle(Color(.textSecondary))
                    }
                }
            }
        }
    }

    // MARK: - Písmo

    // Ukázka všech textových stylů s jejich názvem z Figmy.
    private let textStyles: [(name: String, style: TextStyle)] = [
        ("Titulek/1", .heading1), ("Titulek/2", .heading2), ("Titulek/3", .heading3),
        ("Text/Tučný", .textBold), ("Text/Běžný", .textRegular),
        ("Popis/Tučný", .descriptionBold), ("Popis/Běžný", .descriptionRegular),
        ("Drobný/Tučný", .smallBold), ("Drobný/Běžný", .smallRegular), ("Mikro/Tučný", .microBold),
    ]

    private var typography: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Písmo")
            Card {
                // Čísla se formátují podle nastavení telefonu, nikdy ručně.
                Text(Decimal(1_248_530), format: .currency(code: "CZK").precision(.fractionLength(0)))
                    .textStyle(.numberHero)
                Text(Decimal(612_340), format: .currency(code: "CZK").precision(.fractionLength(0)))
                    .textStyle(.numberLarge)
                ForEach(textStyles.indices, id: \.self) { index in
                    Text(textStyles[index].name)
                        .textStyle(textStyles[index].style)
                }
                Text("1 2 3")
                    .textStyle(.keypad)
            }
            .foregroundStyle(Color(.textPrimary))
        }
    }

    // MARK: - Tlačítka

    private var buttons: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Tlačítko")
            Button("Pokračovat") {}
                .buttonStyle(AppButtonStyle(.primary))
            Button("Pokračovat") {}
                .buttonStyle(AppButtonStyle(.secondary))
            Button("Už mám účet – přihlásit se") {}
                .buttonStyle(AppButtonStyle(.quiet))
            Button {} label: {
                Label("Přidat transakci", systemImage: "plus")
            }
            .buttonStyle(AppButtonStyle(.primary))
            Button {} label: {
                Label("Odhlásit se", systemImage: "rectangle.portrait.and.arrow.right")
            }
            .buttonStyle(AppButtonStyle(.destructive))
            Button("Zakázané tlačítko") {}
                .buttonStyle(AppButtonStyle(.primary))
                .disabled(true)

            // Menší tlačítka vedle sebe (Detail aktiva).
            HStack(spacing: 8) {
                Button {} label: {
                    Label("Transakce", systemImage: "plus")
                }
                Button {} label: {
                    Label("Upozornění", systemImage: "bell")
                }
                Button {} label: {
                    Label("Sledovat", systemImage: "star")
                }
            }
            .buttonStyle(AppButtonStyle(.secondary, isCompact: true))

            // Bílé tlačítko a období na ploše značky.
            VStack(spacing: 16) {
                PeriodPicker(selection: $brandPeriod, surface: .brand)
                Button("Pokračovat") {}
                    .buttonStyle(AppButtonStyle(.white))
            }
            .padding(16)
            .background(Color(.bgBrand), in: RoundedRectangle(cornerRadius: 24))
        }
    }

    // MARK: - Čipy

    private var chips: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Čip")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(["Vše", "Aktiva", "Účty", "Transakce", "Novinky"], id: \.self) { title in
                        Chip(title: title, isSelected: selectedChip == title) {
                            selectedChip = title
                        }
                    }
                }
            }
        }
    }

    // MARK: - Období

    private var periods: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Období")
            PeriodPicker(selection: $period)
            // Stejný přepínač s jinými možnostmi (záložka Sledované).
            SegmentedPicker(selection: $watchlistSection)
        }
    }

    // MARK: - Štítky

    private var badges: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Štítek")
            HStack(spacing: 8) {
                Badge("Ověřený účet", kind: .positive)
                Badge("Ztráta", kind: .negative)
                Badge("Pozor", kind: .warning)
            }
            HStack(spacing: 8) {
                Badge("Shrnutí AI", kind: .brand, icon: "sparkles")
                Badge("Povinné", kind: .neutral)
            }
        }
    }

    // MARK: - Řádky aktiv

    private var assetRows: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Řádek aktiva", actionTitle: "Vše") {}
            Card(padding: 0, spacing: 0) {
                // Desetinná čísla se zadávají textem, aby se do Decimal dostala přesně.
                AssetRow(ticker: "NVDA", name: "NVIDIA", detail: "8 ks · Trading 212",
                         value: pricesChanged ? 29_105 : 28_416, currencyCode: "CZK",
                         change: Decimal(string: pricesChanged ? "0.057" : "0.032"))
                RowDivider(leading: 72)
                AssetRow(ticker: "ČEZ", name: "ČEZ", detail: "40 ks · XTB",
                         value: pricesChanged ? 39_412 : 39_880, currencyCode: "CZK",
                         change: Decimal(string: pricesChanged ? "-0.023" : "-0.011"))
                RowDivider(leading: 72)
                AssetRow(ticker: "BTC", name: "Bitcoin", detail: "0,042 BTC · Coinbase",
                         value: pricesChanged ? 107_830 : 105_960, currencyCode: "CZK",
                         change: Decimal(string: pricesChanged ? "0.018" : "0"))
                RowDivider(leading: 72)
                // Řádek seznamu sledovaných s malým grafem ceny.
                AssetRow(ticker: "AAPL", name: "Apple Inc.", detail: "AAPL · US",
                         value: 5_512, currencyCode: "CZK", change: Decimal(string: "0.012"),
                         chartPoints: SampleData.priceHistory.filter { $0.assetId == 1 }
                             .map { ValuePoint(date: $0.priceDate, value: $0.closePrice) })
            }
            // Změna uvnitř withAnimation – čísla se protočí na nové hodnoty.
            Button("Změnit ceny") {
                withAnimation(.snappy) {
                    pricesChanged.toggle()
                }
            }
            .buttonStyle(AppButtonStyle(.secondary))
        }
    }

    // MARK: - Pole

    private var fields: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader(title: "Pole")
            FormField(label: "E-mail", text: $email, prompt: "jan.novak@email.cz", icon: "envelope")
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
            FormField(label: "Heslo", text: $password, icon: "lock", isSecure: true)
            FormField(label: "Počet kusů", text: $quantity, suffix: "ks")
                .keyboardType(.decimalPad)
            PickerField(label: "Broker", selection: $brokerId) {
                ForEach(SampleData.brokers) { broker in
                    Text(broker.name).tag(Optional(broker.id))
                }
                Text("Jiný broker").tag(Int?.none)
            } value: {
                Text(SampleData.brokers.first { $0.id == brokerId }?.name ?? "Jiný broker")
            }
        }
    }

    // MARK: - Řádky nastavení

    private var settingsRows: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Řádek nastavení a přepínač")
            Card(padding: 0, spacing: 0) {
                SettingsRow(icon: "key", title: "Zdroje dat", accessory: .chevron(value: "Vše aktivní"))
                RowDivider(leading: 62)
                SettingsRow(icon: "faceid", title: "Face ID", subtitle: "Odemknutí jedním pohledem",
                            accessory: .toggle($faceID))
                RowDivider(leading: 68)
                SettingsRow(icon: "lock", title: "PIN kód", subtitle: "6 číslic jako záloha",
                            accessory: .badge("Povinné", .neutral))
            }
        }
    }

    // MARK: - Logo

    private var logos: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Logo aplikace")
            HStack(alignment: .center, spacing: 24) {
                AppLogo(size: 64)
                    .floatingShadow()
                AppLogo(size: 40)
            }
        }
    }
}

// Náhled v Xcode. Formát čísel se řídí jazykem a oblastí, proto je tu
// nastavená čeština – v telefonu se použije nastavení uživatele.
#Preview("Světlý režim") {
    ComponentCatalog()
        .environment(\.locale, Locale(identifier: "cs_CZ"))
}

#Preview("Tmavý režim") {
    ComponentCatalog()
        .environment(\.locale, Locale(identifier: "cs_CZ"))
        .preferredColorScheme(.dark)
}

// Velké písmo pro zrakově postižené (Nastavení → Zpřístupnění → Větší text).
// Slouží ke kontrole, že se komponenty zvětší a text se neořízne.
#Preview("Velké písmo") {
    ComponentCatalog()
        .environment(\.locale, Locale(identifier: "cs_CZ"))
        .dynamicTypeSize(.accessibility2)
}
