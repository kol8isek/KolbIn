// Serverová funkce delete-account: smaže účet uživatele, který ji zavolal.
//
// Aplikace má jen veřejný klíč (publishable) a ten smazat účet nedovolí. Proto
// účet maže tahle funkce na serveru tajným klíčem (secret), který se do aplikace
// nikdy nedostane. Smazáním uživatele v auth.users zmizí díky ON DELETE CASCADE
// i jeho profil a všechna data: portfolia, transakce, watchlisty, cenová
// upozornění, profily importu, propojení s brokery a záznamy v api_usage.
//
// Volání se do api_usage nezapočítává: řádky v api_usage se smažou spolu s účtem.

import { createClient } from "npm:@supabase/supabase-js@2";

Deno.serve(async (req) => {
  // Aplikace funkci volá metodou POST (výchozí v knihovně supabase-swift).
  if (req.method !== "POST") {
    return Response.json({ error: "Použijte metodu POST." }, { status: 405 });
  }

  // Přihlašovací token uživatele posílá aplikace v hlavičce „Authorization: Bearer …“.
  const token = req.headers.get("Authorization")?.replace("Bearer ", "");
  if (!token) {
    return Response.json({ error: "Chybí přihlášení." }, { status: 401 });
  }

  // Tajný klíč předává Supabase funkci v proměnné prostředí, v kódu ani v Gitu není.
  // Hostovaná Supabase ho má v SUPABASE_SECRET_KEYS (pod názvem "default"),
  // vlastní instalace na VPS může mít jen starší SUPABASE_SERVICE_ROLE_KEY.
  const secretKeys = Deno.env.get("SUPABASE_SECRET_KEYS");
  const secretKey = secretKeys
    ? JSON.parse(secretKeys)["default"]
    : Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");

  // Klient s tajným klíčem smí spravovat účty a obchází pravidla RLS.
  const admin = createClient(Deno.env.get("SUPABASE_URL")!, secretKey!);

  // Zjistí, komu token patří. Smaže se vždy jen účet toho, kdo funkci zavolal:
  // aplikace žádné id neposílá, takže cizí účet smazat nejde.
  const { data, error } = await admin.auth.getUser(token);
  if (error || !data.user) {
    return Response.json({ error: "Přihlášení neplatí." }, { status: 401 });
  }

  const { error: deleteError } = await admin.auth.admin.deleteUser(data.user.id);
  if (deleteError) {
    // Podrobnosti jsou jen v záznamech funkce (Logs), uživateli se neposílají.
    console.error("Smazání účtu selhalo:", deleteError.message);
    return Response.json({ error: "Účet se nepodařilo smazat." }, { status: 500 });
  }

  return Response.json({ deleted: true });
});
