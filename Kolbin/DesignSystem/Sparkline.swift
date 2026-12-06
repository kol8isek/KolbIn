import Charts
import SwiftUI

// Malý graf bez os (Swift Charts): jen čára průběhu hodnoty. Zelená, když je poslední
// hodnota aspoň taková jako první, jinak červená. Je na kartě účtu na Přehledu
// (hodnota účtu za rok) a v řádku seznamu sledovaných (cena za poslední měsíc).
// Velikost určuje obrazovka přes .frame. Je jen ozdobou – čísla jsou vedle
// v textu, proto ho VoiceOver přeskočí.
//
//     Sparkline(points: points)
//         .frame(width: 56, height: 26)
struct Sparkline: View {
    let points: [ValuePoint]   // od nejstarší hodnoty

    var body: some View {
        if points.count >= 2, let first = points.first?.value, let last = points.last?.value {
            let color = last >= first ? Color(.statusPositive) : Color(.statusNegative)
            Chart(points, id: \.date) { point in
                // Graf potřebuje Double; jde jen o výšku čáry, s penězi se tu nepočítá.
                LineMark(x: .value("Den", point.date),
                         y: .value("Hodnota", NSDecimalNumber(decimal: point.value).doubleValue))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(color)
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            // Osa Y od nejnižší hodnoty, ne od nuly – jinak by čára byla skoro rovná.
            .chartYScale(domain: .automatic(includesZero: false))
            .accessibilityHidden(true)
        } else {
            // Z jedné hodnoty čára nevznikne – místo zůstane prázdné.
            Color.clear
        }
    }
}
