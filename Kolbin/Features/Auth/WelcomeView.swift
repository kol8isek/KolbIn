import SwiftUI

// Obrazovka Úvod: první, co vidí nepřihlášený uživatel.
// Nahoře logo a ilustrace na modrém pozadí, dole panel s textem a tlačítky.
// Úvod má tři stránky, které se po pěti sekundách přepínají samy a jdou posunout prstem.
// NavigationStack umožní z Úvodu otevřít Registraci, Přihlášení a další obrazovky účtu
// se systémovým tlačítkem Zpět.
struct WelcomeView: View {
    // Seznam otevřených obrazovek nad Úvodem. Obrazovky ho dostávají (@Binding),
    // aby mohly otevřít další obrazovku, nebo se vrátit.
    @State private var path: [AuthRoute] = []

    // Právě zobrazená stránka.
    @State private var page: WelcomePage = .portfolio
    // Ilustrace se poprvé objeví až po zobrazení obrazovky, aby bylo vidět jejich naskočení.
    @State private var hasAppeared = false
    // Stránky se střídají samy, dokud je uživatel sám neposune.
    @State private var isAutoAdvancing = true
    // Odliší přepnutí časovačem od posunutí prstem (viz onChange(of: page)).
    @State private var isAdvancingByTimer = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                header
                    .padding(.horizontal, 24)
                    .padding(.top, 8)
                    .padding(.bottom, 18)
                illustrations
                bottomPanel
            }
            .background {
                // Stejný modrý přechod jako v logu, přes celou obrazovku i pod stavovým řádkem.
                BrandBackground()
            }
            // Na Úvodu není navigační lišta. Bílé písmo ve stavovém řádku (hodiny, baterie),
            // aby bylo vidět i na tmavě modrém pozadí ve světlém režimu.
            .toolbar(.hidden, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            // Ke každé položce seznamu path patří obrazovka, která se otevře.
            .navigationDestination(for: AuthRoute.self) { route in
                destination(for: route)
            }
            .onAppear {
                hasAppeared = true
            }
            // Automatické přepínání. .task(id:) se spustí znovu po každé změně stránky,
            // takže každá stránka je vidět celých pět sekund. Při odchodu na jinou
            // obrazovku (Registrace) se úloha sama zruší.
            // S VoiceOverem nebo Omezit pohyb se stránky samy nepřepínají: obsah,
            // který se mění sám, by nevidomému uživateli přeskakoval pod rukama.
            .task(id: page) {
                guard isAutoAdvancing, !reduceMotion, !voiceOverEnabled else { return }
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled, isAutoAdvancing else { return }
                isAdvancingByTimer = true
                withAnimation(.easeInOut(duration: 0.5)) {
                    page = page.next
                }
            }
            // Změnu, kterou neudělal časovač, udělal uživatel: automatické přepínání skončí.
            .onChange(of: page) {
                if isAdvancingByTimer {
                    isAdvancingByTimer = false
                } else {
                    isAutoAdvancing = false
                }
            }
        }
    }

    @ViewBuilder
    private func destination(for route: AuthRoute) -> some View {
        switch route {
        case .signIn:
            SignInView(path: $path)
        case .signUp:
            SignUpView(path: $path)
        case .verifyEmail(let email):
            VerifyEmailView(email: email, path: $path)
        case .forgotPassword(let email):
            ForgotPasswordView(email: email, path: $path)
        case .document(let title):
            // Podmínky používání a zásady ochrany soukromí vzniknou před vydáním.
            AuthComingSoonView(title: title, systemImage: "doc.text", step: "8")
        }
    }

    // Logo a název aplikace. Při přepínání stránek zůstávají na místě.
    private var header: some View {
        HStack(spacing: 12) {
            AppLogo(size: 34)
            Text(AppInfo.name)
                .textStyle(.heading2)
                .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // Ilustrace stránek. TabView ve stylu .page je vodorovně posuvný seznam stránek,
    // vybraná stránka je svázaná s proměnnou page (tag určuje, která je která).
    private var illustrations: some View {
        TabView(selection: $page) {
            ForEach(WelcomePage.allCases, id: \.self) { item in
                illustration(for: item, isActive: hasAppeared && item == page)
                    // Kousek místa nahoře, aby se neořízl stín karty.
                    .padding(.top, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .tag(item)
            }
        }
        // Bez systémových teček: stránky ukazuje vlastní ukazatel v panelu dole.
        .tabViewStyle(.page(indexDisplayMode: .never))
    }

    @ViewBuilder
    private func illustration(for item: WelcomePage, isActive: Bool) -> some View {
        switch item {
        case .portfolio:
            WelcomePortfolioIllustration(isActive: isActive)
        case .charts:
            WelcomeChartIllustration(isActive: isActive)
        case .news:
            WelcomeNewsIllustration(isActive: isActive)
        }
    }

    // Bílý panel dole se zaoblenými horními rohy.
    private var bottomPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageDots(count: WelcomePage.allCases.count, current: page.rawValue)
                // VoiceOver přečte „Stránka 1 z 3“, přejetím prstem nahoru a dolů
                // se stránky přepínají.
                .accessibilityElement()
                .accessibilityLabel("Stránka \(page.rawValue + 1) z \(WelcomePage.allCases.count)")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: show(page.next)
                    case .decrement: show(page.previous)
                    @unknown default: break
                    }
                }
                .padding(.bottom, 20)

            pageTexts
                .padding(.bottom, 28)

            // Přidáním do seznamu path se otevře další obrazovka.
            Button("Vytvořit účet") {
                path.append(.signUp)
            }
            .buttonStyle(AppButtonStyle(.primary))

            Button("Už mám účet – přihlásit se") {
                path.append(.signIn)
            }
            .buttonStyle(AppButtonStyle(.quiet))
            .padding(.top, 8)
        }
        // fixedSize: text se zalomí do potřebného počtu řádků a neořízne se.
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .padding(.bottom, 8)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32)
                .fill(Color(.bgSurface))
                // Panel pokračuje až ke spodnímu okraji displeje (pod indikátor Home).
                .ignoresSafeArea(edges: .bottom)
        }
    }

    // Nadpis a text všech stránek přes sebe, vidět je jen ten aktuální. Panel má tak
    // pořád výšku nejdelšího textu a tlačítka pod ním při přepínání neposkakují.
    private var pageTexts: some View {
        ZStack(alignment: .topLeading) {
            ForEach(WelcomePage.allCases, id: \.self) { item in
                VStack(alignment: .leading, spacing: 12) {
                    Text(item.title)
                        .textStyle(.heading1)
                        .foregroundStyle(Color(.textPrimary))
                    Text(item.message)
                        .textStyle(.textRegular)
                        .foregroundStyle(Color(.textSecondary))
                }
                // Každý text dostane tolik řádků, kolik potřebuje, a nezkrátí se.
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .opacity(item == page ? 1 : 0)
                .accessibilityHidden(item != page)
            }
        }
        // Texty se prolnou.
        .animation(.easeOut(duration: 0.25), value: page)
        // Stránky jde posunout prstem i tady, nejen na ilustraci.
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 20)
                .onEnded { value in
                    if value.translation.width < -40 {
                        show(page.next)
                    } else if value.translation.width > 40 {
                        show(page.previous)
                    }
                }
        )
    }

    // Přepne na stránku, kterou zvolil uživatel. Za poslední stránkou už další není.
    private func show(_ newPage: WelcomePage) {
        guard newPage != page else { return }
        if newPage == .portfolio && page == .news { return }
        withAnimation(.easeInOut(duration: 0.35)) {
            page = newPage
        }
    }
}

// Stránky Úvodu s nadpisem a textem pro panel dole.
private enum WelcomePage: Int, CaseIterable {
    case portfolio, charts, news

    var title: String {
        switch self {
        case .portfolio: return "Všechny investice.\nJedno místo."
        case .charts: return "Víte, jak se\nvám daří."
        case .news: return "Nic důležitého\nvám neuteče."
        }
    }

    var message: String {
        switch self {
        case .portfolio:
            return "XTB, Trading 212 i kryptoměny přehledně pohromadě – hodnota, výnosy i novinky na jednom místě."
        case .charts:
            return "Graf hodnoty za den, měsíc i rok a výkonnost každého účtu v korunách i procentech."
        case .news:
            return "Novinky k vašim akciím se shrnutím od AI a upozornění, když cena dosáhne vaší hranice."
        }
    }

    // Další stránka. Za poslední následuje zase první (automatické přepínání dokola).
    var next: WelcomePage {
        WelcomePage(rawValue: (rawValue + 1) % Self.allCases.count) ?? .portfolio
    }

    // Předchozí stránka. Před první už žádná není.
    var previous: WelcomePage {
        WelcomePage(rawValue: rawValue - 1) ?? self
    }
}

// Ukazatel stránek nad nadpisem. Aktuální stránka je protáhlá kapsle, ostatní jsou tečky;
// při přepnutí se kapsle plynule přelije na novou stránku.
private struct PageDots: View {
    let count: Int
    let current: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(index == current ? Color(.textBrand) : Color(.bgSurface3))
                    .frame(width: index == current ? 22 : 6, height: 6)
            }
        }
        .animation(.easeOut(duration: 0.25), value: current)
    }
}

#Preview("Světlý režim") {
    WelcomeView()
        .environment(AccountService())
        .environment(\.locale, Locale(identifier: "cs_CZ"))
}

#Preview("Tmavý režim") {
    WelcomeView()
        .environment(AccountService())
        .environment(\.locale, Locale(identifier: "cs_CZ"))
        .preferredColorScheme(.dark)
}
