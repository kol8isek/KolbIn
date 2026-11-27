import Foundation

extension String {
    // Zda text vypadá jako e-mailová adresa: něco@něco.něco, bez mezer.
    // Je to jen rychlá kontrola tvaru při psaní (zelená fajfka v poli E-mail).
    // Jestli adresa opravdu existuje, ověří až server.
    var isValidEmail: Bool {
        let email = trimmingCharacters(in: .whitespaces)
        // #/…/# je regulární výraz – vzor, kterému musí odpovídat celý text:
        //   [^@\s]+   aspoň jeden znak, který není zavináč ani mezera
        //   @         zavináč
        //   [^@\s]+\.[^@\s]+   doména, ve které je aspoň jedna tečka
        return email.wholeMatch(of: #/[^@\s]+@[^@\s]+\.[^@\s]+/#) != nil
    }
}
