import SwiftUI

// Obrazovka Úvod: první, co vidí nepřihlášený uživatel.
// Nahoře je ilustrace na modrém pozadí, dole panel s textem a tlačítky.
// NavigationStack umožní z Úvodu otevřít Registraci, Přihlášení a další obrazovky účtu
// se systémovým tlačítkem Zpět.
struct WelcomeView: View {
    // Seznam otevřených obrazovek nad Úvodem. Obrazovky ho dostávají (@Binding),
    // aby mohly otevřít další obrazovku, nebo se vrátit.
    @State private var path: [AuthRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                WelcomeIllustration()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                bottomPanel
            }
            .background {
                // Stejný modrý přechod jako v logu, přes celou obrazovku i pod stavovým řádkem.
                ZStack {
                    LinearGradient(
                        colors: [Color(.logoGradientStart), Color(.logoGradientEnd)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    DotPattern()
                }
                .ignoresSafeArea()
            }
            // Na Úvodu není navigační lišta. Bílé písmo ve stavovém řádku (hodiny, baterie),
            // aby bylo vidět i na tmavě modrém pozadí ve světlém režimu.
            .toolbar(.hidden, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            // Ke každé položce seznamu path patří obrazovka, která se otevře.
            .navigationDestination(for: AuthRoute.self) { route in
                destination(for: route)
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

    // Bílý panel dole se zaoblenými horními rohy.
    private var bottomPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageDots(count: 3, current: 0)
                .padding(.bottom, 20)

            Text("Všechny investice.\nJedno místo.")
                .textStyle(.heading1)
                .foregroundStyle(Color(.textPrimary))
                .padding(.bottom, 12)

            Text("XTB, Trading 212 i kryptoměny přehledně pohromadě – hodnota, výnosy i novinky na jednom místě.")
                .textStyle(.textRegular)
                .foregroundStyle(Color(.textSecondary))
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
}

// Ukazatel stránek nad nadpisem. Zatím je jen jedna stránka,
// další dvě s animovanými přechody přibudou později.
private struct PageDots: View {
    let count: Int
    let current: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(index == current ? Color(.textBrand) : Color(.bgSurface3))
                    // Aktuální stránka je protáhlá kapsle, ostatní jsou tečky.
                    .frame(width: index == current ? 22 : 6, height: 6)
            }
        }
        .accessibilityHidden(true)
    }
}

// Jemný vzor z teček na modrém pozadí. Tečky jsou vidět vpravo nahoře
// a vlevo dole, uprostřed se ztrácejí (podle Figmy).
private struct DotPattern: View {
    var body: some View {
        // Canvas kreslí přímo do plochy – tady stovky malých koleček v mřížce.
        Canvas { context, size in
            let spacing: CGFloat = 13
            let dotSize: CGFloat = 2.5
            for x in stride(from: spacing / 2, to: size.width, by: spacing) {
                for y in stride(from: spacing / 2, to: size.height, by: spacing) {
                    let dot = CGRect(x: x - dotSize / 2, y: y - dotSize / 2, width: dotSize, height: dotSize)
                    context.fill(Path(ellipseIn: dot), with: .color(.white.opacity(0.22)))
                }
            }
        }
        // Maska určuje, kde jsou tečky vidět: černá = vidět, průhledná = schované.
        .mask {
            LinearGradient(
                colors: [.black, .clear, .clear, .black.opacity(0.7)],
                startPoint: .topTrailing,
                endPoint: .bottomLeading
            )
        }
        .accessibilityHidden(true)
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
