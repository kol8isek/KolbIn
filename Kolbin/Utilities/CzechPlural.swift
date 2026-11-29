import Foundation

// Tvar slova podle počtu. Čeština má tři tvary: 1 účet, 2–4 účty, 0 a 5 a víc účtů
// (i 21 a 22 účtů, rozhoduje celé číslo, ne poslední číslice).
//
//     czechPlural(3, one: "účet", few: "účty", many: "účtů")   // „účty“
//
// Samotné číslo se formátuje zvlášť: "\(count.formatted()) \(czechPlural(…))".
func czechPlural(_ count: Int, one: String, few: String, many: String) -> String {
    switch count {
    case 1:
        return one
    case 2...4:
        return few
    default:
        return many
    }
}
