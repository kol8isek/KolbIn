import SwiftUI

// Horní část obrazovky Úvod: logo s názvem, ukázková karta s hodnotou portfolia,
// řádek s akcií a štítek o ochraně dat. Čísla jsou jen ilustrace, ne data uživatele,
// proto je VoiceOver nečte.
struct WelcomeIllustration: View {
    var body: some View {
        // ViewThatFits vybere první variantu, která se vejde. Na menším displeji
        // nebo při velkém písmu se ilustrace vynechá a zůstane jen logo a štítek.
        ViewThatFits(in: .vertical) {
            fullLayout
            compactLayout
        }
        .padding(.top, 8)
    }

    private var fullLayout: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 24)
                .padding(.bottom, 26)

            totalValueCard
                .padding(.leading, 32)
                .padding(.trailing, 88)
                // Karta s akcií přesahuje přes pravý dolní roh velké karty.
                .overlay(alignment: .bottomTrailing) {
                    holdingCard
                        .padding(.trailing, 19)
                        .offset(y: 50)
                }
                .accessibilityHidden(true)
                .padding(.bottom, 84)

            privacyBadge
                .padding(.horizontal, 32)
        }
    }

    private var compactLayout: some View {
        VStack(alignment: .leading, spacing: 24) {
            header
            privacyBadge
        }
        .padding(.horizontal, 24)
    }

    // Logo a název aplikace.
    private var header: some View {
        HStack(spacing: 12) {
            AppLogo(size: 34)
            Text(AppInfo.name)
                .textStyle(.heading2)
                .foregroundStyle(.white)
        }
        .accessibilityElement(children: .combine)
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
                // Decimal(124) / 1000 = přesně 0,124 (Decimal se nevytváří z desetinného čísla Double).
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

    // Ukázkový řádek s akcií.
    private var holdingCard: some View {
        HStack(spacing: 10) {
            AssetLogo(ticker: "AAPL")
            VStack(alignment: .leading, spacing: 0) {
                Text("Apple")
                    .textStyle(.textBold)
                    .foregroundStyle(Color(.textPrimary))
                Text("12 ks · XTB")
                    .textStyle(.descriptionRegular)
                    .foregroundStyle(Color(.textSecondary))
            }
            Badge((Decimal(24) / 1000).formatted(.percent.precision(.fractionLength(1)).sign(strategy: .always())),
                  kind: .positive)
                .padding(.leading, 8)
        }
        .lineLimit(1)
        .padding(12)
        .background(Color(.bgSurface), in: RoundedRectangle(cornerRadius: 22))
        .floatingShadow()
    }

    // Štítek se zámkem na modrém pozadí.
    private var privacyBadge: some View {
        Label("Vaše data vidíte jen vy", systemImage: "lock")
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
