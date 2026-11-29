import Foundation

// Adresa serveru a veřejný klíč – jediné místo v aplikaci, kde jsou.
// Při přechodu z vývojového serveru (hostovaná Supabase Free) na vlastní VPS
// se změní jen tyto dvě hodnoty.
//
// Veřejný klíč (publishable) je určený ke zveřejnění: sám nic neodemkne,
// data chrání přihlášení a pravidla RLS v databázi. Tajný klíč sem nepatří.
enum SupabaseConfig {
    // Vykřičník říká „tady adresa určitě je“. Je to pevný text, který jsme napsali sami,
    // takže kdyby byl chybný, aplikace spadne hned při prvním spuštění během vývoje.
    static let url = URL(string: "https://dfcbpdvqjuxfvqvaptup.supabase.co")!
    static let publishableKey = "sb_publishable_zgWa4Ap6PVF8DgY1-VpJdw_uvqmkjPY"

    // Adresa, na kterou vede odkaz pro obnovu hesla z e-mailu. Začíná vlastním
    // schématem aplikace (Kolbin/Info.plist), takže ji iOS otevře v této aplikaci.
    // Stejná adresa musí být v administraci Supabase mezi povolenými (Redirect URLs).
    static let passwordResetURL = URL(string: "io.github.kol8isek.portfolio://obnova-hesla")!
}
