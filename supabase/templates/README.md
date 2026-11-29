# E-maily účtu (Supabase Auth)

Šablony e-mailů, které Supabase posílá při registraci a obnově hesla, a postup nastavení odesílání.

| Soubor | Šablona v Supabase | Předmět |
|---|---|---|
| `confirmation.html` | Confirm sign up | Váš ověřovací kód |
| `recovery.html` | Reset password | Nastavení nového hesla |

## Proč vlastní SMTP

Od 3. 6. 2026 nejde v nových projektech na Supabase Free upravovat šablony e-mailů, dokud se posílají vestavěnou službou Supabase. Vestavěná služba navíc posílá jen na adresy členů týmu projektu a nejvýš 2 e-maily za hodinu. Vlastní SMTP (zdarma na všech tarifech) obojí řeší. Na vývoj se používá **SMTP Gmailu** s heslem aplikace, před vydáním se přejde na službu s vlastní doménou.

Brevo se zkoušelo a nevyšlo: účet založený přes „Přihlásit se přes Apple“ se skrytým e-mailem nejde ověřit, protože Apple ověřovací e-maily od Brevo nepřeposílá.

Přihlašovací údaje k SMTP (hlavně heslo aplikace) se zadávají jen do administrace Supabase. Do projektu ani do Gitu nepatří.

## 1. Gmail (odesílání e-mailů)

1. Účet Google se zapnutým **dvoufázovým ověřením** (myaccount.google.com → Zabezpečení). Bez něj heslo aplikace vytvořit nejde.
2. **Heslo aplikace:** myaccount.google.com/apppasswords → název např. `Supabase` → Vytvořit. Ukáže se 16 znaků jen jednou – rovnou je vložit do Supabase (bez mezer).
3. Když heslo aplikace unikne nebo už není potřeba, smaže se na stejné stránce. Heslo k účtu Google se tím nemění.

Odesílatel je vždy tahle gmailová adresa a uživatelé ji v e-mailu uvidí. Gmail pošle asi 500 e-mailů denně. Na vývoj to stačí, na ostrý provoz ne.

## 2. Supabase – SMTP

Authentication → Emails → SMTP Settings → zapnout **Enable Custom SMTP**:

| Pole | Hodnota |
|---|---|
| Sender email | gmailová adresa (stejná jako Username) |
| Sender name | `Kolbin (vývoj)` |
| Host | `smtp.gmail.com` |
| Port number | `587` |
| Username | gmailová adresa |
| Password | heslo aplikace z kroku 1 |

Pak Authentication → Rate Limits → limit e-mailů (po zapnutí vlastního SMTP 30 za hodinu) – na vývoj stačí.

## 3. Supabase – šablony a nastavení přihlašování

1. Authentication → Emails → Templates → **Confirm sign up**: předmět `Váš ověřovací kód`, do Source vložit obsah `confirmation.html`.
2. Stejně **Reset password**: předmět `Nastavení nového hesla`, obsah `recovery.html`.
3. Authentication → Sign In / Providers → Email: zapnutý **Confirm email**, **Email OTP Length** 6, **Email OTP Expiration** 3600 s, **Minimum password length** 8, **Password Requirements** „Lowercase, uppercase letters and digits“.
4. Authentication → URL Configuration → Redirect URLs → přidat `io.github.kol8isek.portfolio://obnova-hesla`.

## 4. Vlastní server (VPS)

Na vlastní instalaci Supabase se nic z toho nezadává v administraci, ale v proměnných prostředí služby Auth (soubor `.env` u Dockeru, do Gitu nepatří): `SMTP_HOST`, `SMTP_PORT`, `SMTP_USER`, `SMTP_PASS`, `SMTP_ADMIN_EMAIL`, `SMTP_SENDER_NAME`. Šablony se načítají z adresy, na které jsou tyto soubory dostupné (`GOTRUE_MAILER_TEMPLATES_CONFIRMATION`, `GOTRUE_MAILER_TEMPLATES_RECOVERY`) a předměty z `GOTRUE_MAILER_SUBJECTS_CONFIRMATION` a `GOTRUE_MAILER_SUBJECTS_RECOVERY`. Přesný postup se doplní při přechodu na VPS.
