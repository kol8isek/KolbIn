import SwiftUI

// Období grafu. Popisky jsou podle Figmy: 1D, 1M, 6M, 1R, Vše.
enum ChartPeriod: SegmentOption {
    case day, month, halfYear, year, all

    // Krátký popisek na přepínači.
    var title: String {
        switch self {
        case .day: return "1D"
        case .month: return "1M"
        case .halfYear: return "6M"
        case .year: return "1R"
        case .all: return "Vše"
        }
    }

    // Celý název pro VoiceOver – zkratku „1M“ by nevidomý uživatel nepochopil.
    var spokenTitle: String {
        switch self {
        case .day: return "Den"
        case .month: return "Měsíc"
        case .halfYear: return "Půl roku"
        case .year: return "Rok"
        case .all: return "Vše"
        }
    }
}

// Přepínač období grafu (komponenta Období z Figmy). Je to přepínač SegmentedPicker
// s obdobími grafu; typealias je jen jiné, výstižnější jméno pro stejný typ.
//
//     PeriodPicker(selection: $period)                   // na kartě
//     PeriodPicker(selection: $period, surface: .brand)  // na ploše značky
typealias PeriodPicker = SegmentedPicker<ChartPeriod>
