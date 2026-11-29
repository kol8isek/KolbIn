import SwiftUI

// Ilustrace na stránkách Úvodu. Každá stránka má stejné rozložení: velkou ukázkovou
// kartu, menší kartu přes její pravý dolní roh a štítek na modrém pozadí.
// Čísla v kartách jsou jen ilustrace, ne data uživatele, proto je VoiceOver nečte.
struct WelcomeIllustrationLayout<MainCard: View, FloatingCard: View>: View {
    // Je stránka právě vidět? Prvky se pak postupně objeví (viz welcomeEntrance).
    let isActive: Bool
    // Text a ikona štítku pod kartami.
    let label: String
    let systemImage: String
    @ViewBuilder let mainCard: MainCard
    @ViewBuilder let floatingCard: FloatingCard

    var body: some View {
        // ViewThatFits vybere první variantu, která se vejde. Na menším displeji
        // nebo při velkém písmu se karty vynechají a zůstane jen štítek.
        ViewThatFits(in: .vertical) {
            fullLayout
            labelView
                .padding(.horizontal, 24)
        }
    }

    private var fullLayout: some View {
        VStack(alignment: .leading, spacing: 0) {
            mainCard
                .welcomeEntrance(isActive)
                .padding(.leading, 32)
                .padding(.trailing, 88)
                // Menší karta přesahuje přes pravý dolní roh velké karty.
                .overlay(alignment: .bottomTrailing) {
                    floatingCard
                        .welcomeEntrance(isActive, delay: 0.12)
                        .padding(.trailing, 19)
                        .offset(y: 50)
                }
                .accessibilityHidden(true)
                // Karty jsou jen obrázek: klepnutí projde k přepínání stránek.
                .allowsHitTesting(false)
                .padding(.bottom, 84)

            labelView
                .welcomeEntrance(isActive, delay: 0.24)
                .padding(.horizontal, 32)
        }
        // Ilustrace má jen svou přirozenou výšku. Jinak by volné místo na stránce
        // dostal pružný prvek (třeba přepínač období) a natáhl by se.
        .fixedSize(horizontal: false, vertical: true)
    }

    // Štítek s ikonou na modrém pozadí.
    private var labelView: some View {
        Label(label, systemImage: systemImage)
            .textStyle(.descriptionBold)
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.white.opacity(0.1), in: Capsule())
            .overlay {
                Capsule().strokeBorder(.white.opacity(0.25), lineWidth: 1)
            }
    }
}

// Menší plovoucí karta s řádkem: logo, název, popis a štítek se změnou.
struct WelcomeRowCard: View {
    let ticker: String
    let title: String
    let detail: String
    let change: Decimal   // podíl: 0,024 znamená 2,4 %

    var body: some View {
        HStack(spacing: 10) {
            AssetLogo(ticker: ticker)
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .textStyle(.textBold)
                    .foregroundStyle(Color(.textPrimary))
                Text(detail)
                    .textStyle(.descriptionRegular)
                    .foregroundStyle(Color(.textSecondary))
            }
            Badge(change.formatted(.percent.precision(.fractionLength(1)).sign(strategy: .always())),
                  kind: .positive)
                .padding(.leading, 8)
        }
        .lineLimit(1)
        .padding(12)
        .background(Color(.bgSurface), in: RoundedRectangle(cornerRadius: 22))
        .floatingShadow()
    }
}

// Vstup prvku ilustrace: když se stránka ukáže, prvek se plynule objeví z 95 % velikosti
// a kousek níž (nikdy ne z nuly, to působí trhaně). delay zajistí, že prvky naskočí
// postupně. Při zapnutém Omezit pohyb se prvek jen prolne, bez posunu a zvětšení.
private struct WelcomeEntrance: ViewModifier {
    let isActive: Bool
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let isMoving = !isActive && !reduceMotion
        content
            .opacity(isActive ? 1 : 0)
            .scaleEffect(isMoving ? 0.95 : 1)
            .offset(y: isMoving ? 12 : 0)
            // ease-out: rychlý začátek a měkké dobrzdění, působí svižně.
            .animation(.easeOut(duration: 0.35).delay(isActive ? delay : 0), value: isActive)
    }
}

extension View {
    func welcomeEntrance(_ isActive: Bool, delay: Double = 0) -> some View {
        modifier(WelcomeEntrance(isActive: isActive, delay: delay))
    }
}

// MARK: - 1. stránka: všechny investice na jednom místě

struct WelcomePortfolioIllustration: View {
    let isActive: Bool

    var body: some View {
        WelcomeIllustrationLayout(isActive: isActive, label: "Vaše data vidíte jen vy", systemImage: "lock") {
            totalValueCard
        } floatingCard: {
            // Decimal(24) / 1000 = přesně 0,024 (Decimal se nevytváří z desetinného čísla Double).
            WelcomeRowCard(ticker: "AAPL", title: "Apple", detail: "12 ks · XTB", change: Decimal(24) / 1000)
        }
    }

    // Ukázková karta „Celková hodnota“ s grafem z teček.
    private var totalValueCard: some View {
        Card(padding: 18, spacing: 10) {
            Text("Celková hodnota")
                .textStyle(.textRegular)
                .foregroundStyle(Color(.textSecondary))

            // Částka i procenta se formátují podle nastavení telefonu.
            Text(Decimal(1_248_530), format: .currency(code: "CZK").precision(.fractionLength(0)))
                .textStyle(.numberLarge)
                .foregroundStyle(Color(.textPrimary))
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            HStack(spacing: 8) {
                Badge((Decimal(124) / 1000).formatted(.percent.precision(.fractionLength(1))),
                      kind: .positive, icon: "triangle.fill")
                Text("za poslední rok")
                    .textStyle(.descriptionRegular)
                    .foregroundStyle(Color(.textTertiary))
            }

            DotBarChart()
                .padding(.top, 10)
        }
    }
}

// Ilustrační graf z teček: deset sloupců po osmi tečkách, rozsvícené tečky stoupají doprava.
private struct DotBarChart: View {
    // Kolik teček je v každém sloupci rozsvícených, zleva doprava.
    private let filled = [3, 4, 3, 5, 4, 6, 4, 5, 6, 8]
    private let rows = 8

    var body: some View {
        HStack(alignment: .bottom, spacing: 5) {
            ForEach(filled.indices, id: \.self) { column in
                VStack(spacing: 3) {
                    ForEach(0..<rows, id: \.self) { row in
                        Capsule()
                            .fill(color(row: row, filledCount: filled[column]))
                            .frame(height: 4)
                    }
                }
            }
        }
    }

    // Barva tečky: zhasnutá (šedá), horní dvě rozsvícené tmavé, ostatní rozsvícené světlé.
    // Řádky se počítají shora, proto rozsvícené začínají až od řádku rows - filledCount.
    private func color(row: Int, filledCount: Int) -> Color {
        let firstFilledRow = rows - filledCount
        if row < firstFilledRow {
            return Color(.bgSurface2)
        } else if row < firstFilledRow + 2 {
            return Color(.chart1)
        } else {
            return Color(.chart3)
        }
    }
}
