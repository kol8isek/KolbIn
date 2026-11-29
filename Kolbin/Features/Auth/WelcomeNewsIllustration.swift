import SwiftUI

// Ilustrace 3. stránky Úvodu: novinka se shrnutím od AI a cenové upozornění,
// které vypadá jako notifikace v iPhonu.
struct WelcomeNewsIllustration: View {
    let isActive: Bool

    var body: some View {
        WelcomeIllustrationLayout(isActive: isActive, label: "Shrnutí novinek od AI", systemImage: "sparkles") {
            newsCard
        } floatingCard: {
            alertCard
        }
    }

    private var newsCard: some View {
        Card(padding: 18, spacing: 10) {
            HStack {
                Badge("Shrnutí AI", kind: .brand, icon: "sparkles")
                Spacer()
                // Čas se formátuje podle nastavení telefonu („před 2 hodinami“).
                Text(Date.now.addingTimeInterval(-2 * 60 * 60), format: .relative(presentation: .named))
                    .textStyle(.descriptionRegular)
                    .foregroundStyle(Color(.textTertiary))
                    .lineLimit(1)
            }

            Text("Apple: tržby za čtvrtletí nad odhady analytiků")
                .textStyle(.textBold)
                .foregroundStyle(Color(.textPrimary))
                .lineLimit(2)

            // Text shrnutí naznačují šedé řádky, v malé ilustraci by se stejně nečetl.
            VStack(alignment: .leading, spacing: 7) {
                summaryLine(gapAtEnd: 0)
                summaryLine(gapAtEnd: 0)
                summaryLine(gapAtEnd: 70)
            }
            .padding(.vertical, 4)

            Text("AAPL · Reuters")
                .textStyle(.descriptionRegular)
                .foregroundStyle(Color(.textTertiary))
        }
    }

    // Šedý řádek naznačující text přes šířku karty. gapAtEnd zkrátí řádek zprava
    // (poslední řádek odstavce bývá kratší).
    private func summaryLine(gapAtEnd: CGFloat) -> some View {
        Capsule()
            .fill(Color(.bgSurface2))
            .frame(height: 8)
            .padding(.trailing, gapAtEnd)
    }

    // Cenové upozornění ve tvaru notifikace.
    private var alertCard: some View {
        HStack(spacing: 10) {
            Image(systemName: "bell.fill")
                .iconFont(size: 18, weight: .semibold)
                .foregroundStyle(Color(.textOnBrand))
                .frame(width: 44, height: 44)
                .background(Color(.bgBrand), in: Circle())
            VStack(alignment: .leading, spacing: 0) {
                Text("Cenové upozornění")
                    .textStyle(.textBold)
                    .foregroundStyle(Color(.textPrimary))
                Text("ČEZ je nad \(Decimal(1_100), format: .currency(code: "CZK").precision(.fractionLength(0)))")
                    .textStyle(.descriptionRegular)
                    .foregroundStyle(Color(.textSecondary))
            }
        }
        .lineLimit(1)
        .padding(12)
        .padding(.trailing, 6)
        .background(Color(.bgSurface), in: RoundedRectangle(cornerRadius: 22))
        .floatingShadow()
    }
}
