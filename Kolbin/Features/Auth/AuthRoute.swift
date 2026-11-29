import Foundation

// Obrazovky, které jdou otevřít z obrazovky Úvod. NavigationStack si drží seznam
// otevřených obrazovek (path) – přidáním do seznamu se obrazovka otevře, odebráním zavře.
// Hashable je potřeba, aby NavigationStack poznal, která obrazovka je která.
enum AuthRoute: Hashable {
    case signIn
    case signUp
    case verifyEmail(email: String)     // zadání šestimístného kódu
    case forgotPassword(email: String)  // e-mail se předvyplní z přihlášení
    case document(title: String)        // podmínky používání, zásady ochrany soukromí
}

// Pole formulářů na obrazovkách účtu – podle nich se přesouvá kurzor (klávesa Další).
enum AuthField: Hashable {
    case email
    case password
    case confirmation
}
