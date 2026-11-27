import Foundation
import Supabase

// Klient serveru Supabase pro celou aplikaci. Přes něj se aplikace přihlašuje
// (supabase.auth), čte a zapisuje tabulky (supabase.from(...)) a volá serverové
// funkce (supabase.functions). V aplikaci je jen jeden, proto je to globální konstanta.
let supabase = SupabaseClient(
    supabaseURL: SupabaseConfig.url,
    supabaseKey: SupabaseConfig.publishableKey,
    options: SupabaseClientOptions(
        auth: .init(
            // Po spuštění hned ohlásí přihlášení uložené v telefonu (v Keychain),
            // i když už vypršelo. Co s prošlým přihlášením, řeší AccountService.
            emitLocalSessionAsInitialSession: true
        )
    )
)
