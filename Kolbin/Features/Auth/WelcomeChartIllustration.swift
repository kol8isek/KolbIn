import SwiftUI

// Ilustrace 2. stránky Úvodu: graf hodnoty portfolia během dne a výkonnost jednoho účtu.
// Čára grafu se při ukázání stránky „nakreslí“ zleva doprava.
struct WelcomeChartIllustration: View {
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Výšky bodů čáry v poměru 0…1 (0 = dole, 1 = nahoře), zleva doprava.
    private let points: [CGFloat] = [0.35, 0.3, 0.42, 0.38, 0.5, 0.46, 0.58, 0.52, 0.66, 0.62, 0.78, 0.9]

    var body: some View {
        WelcomeIllustrationLayout(isActive: isActive, label: "Graf hodnoty i během dne",
                                  systemImage: "chart.xyaxis.line") {
            dayChartCard
        } floatingCard: {
            WelcomeRowCard(ticker: "T212", title: "Trading 212", detail: "4 pozice", change: Decimal(51) / 1000)
        }
    }

    private var dayChartCard: some View {
        Card(padding: 18, spacing: 10) {
            // Zisk za dnešek. Že jde o den, ukazuje vybrané období 1D dole.
            HStack {
                Text(Decimal(3_240), format: .currency(code: "CZK").precision(.fractionLength(0)).sign(strategy: .always()))
                    .textStyle(.numberLarge)
                    .foregroundStyle(Color(.textPrimary))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 8)
                Badge((Decimal(3) / 1000).formatted(.percent.precision(.fractionLength(1))),
                      kind: .positive, icon: "triangle.fill")
            }

            chart
                .frame(height: 52)
                .padding(.vertical, 4)

            // Přepínač období je v ilustraci jen obrázek, vybraný je den (1D).
            PeriodPicker(selection: .constant(.day))
        }
    }

    // Čára grafu a pod ní jemně zbarvená plocha. trim ukáže jen část čáry:
    // od 0 (nic) do 1 (celá), změna se animuje, takže se čára nakreslí.
    // S Omezit pohyb je čára vidět celá hned.
    private var chart: some View {
        let progress: CGFloat = isActive || reduceMotion ? 1 : 0
        return ZStack {
            LineChartShape(points: points, isClosed: true)
                .fill(
                    LinearGradient(colors: [Color(.chart3).opacity(0.35), Color(.chart3).opacity(0)],
                                   startPoint: .top, endPoint: .bottom)
                )
                .opacity(progress)
            LineChartShape(points: points, isClosed: false)
                .trim(from: 0, to: progress)
                .stroke(Color(.chart1), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        }
        .animation(.easeOut(duration: 0.8).delay(isActive ? 0.15 : 0), value: progress)
    }
}

// Lomená čára grafu přes celou šířku. Body jsou rovnoměrně rozložené zleva doprava.
// isClosed: true uzavře čáru k dolnímu okraji, aby šla plocha pod ní vybarvit.
private struct LineChartShape: Shape {
    let points: [CGFloat]
    let isClosed: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard points.count > 1 else { return path }
        for (index, value) in points.enumerated() {
            let x = rect.width * CGFloat(index) / CGFloat(points.count - 1)
            // Souřadnice y roste dolů, proto 1 - value.
            let point = CGPoint(x: x, y: rect.height * (1 - value))
            if index == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        if isClosed {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}
