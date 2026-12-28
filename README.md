# Noti

Minimalista webhook-értesítő iPhone-ra. Csatornát hozol létre, a kapott webhook linkre bármilyen szolgáltatás küldhet kérést, és a telefonodon push értesítés jelenik meg. Nincs regisztráció, nincs bejelentkezés, nincs külső push-szolgáltató.

Részletes termékspecifikáció: [SPEC.md](SPEC.md). Modulhatárok és jogosultságok: [docs/CONTRACT.md](docs/CONTRACT.md).

## Követelmények

- macOS, Xcode (iOS 17 SDK-val), `xcodebuild` a parancssorban
- [Homebrew](https://brew.sh)
- `brew install xcodegen librsvg` (az Xcode-projekt generálásához és az ikon rendereléséhez)
- Node.js 20 vagy újabb, npm (backend)
- Cloudflare-fiók (ingyenes csomag elegendő: Workers + D1)
- Apple Developer Program tagság (APNs és App Group használatához, valódi eszközön)
- iPhone iOS 17 vagy újabb, a Mac-kel azonos Wi-Fi hálózaton fejlesztéshez

## Repó felépítése

```
backend/      Cloudflare Worker (TypeScript, Hono) + D1 séma
apple/        XcodeGen projekt, iOS app, Notification Service Extension, NotiCore csomag
assets/       Logó és ikon forrás SVG-k
scripts/      generate-icons.sh (AppIcon PNG generálása)
docs/         Modulhatárok (CONTRACT.md)
SPEC.md       Termékspecifikáció (a forrás)
```

## 1. Backend beállítása

Minden parancs a `backend/` mappából fut.

```bash
cd backend
npm install
```

### 1.1 D1 adatbázis létrehozása

Egyszer kell megtenni:

```bash
npx wrangler d1 create noti
```

A parancs kiír egy `database_id` értéket. Ezt írd be a `backend/wrangler.toml` fájl `[[d1_databases]]` szakaszába, a jelenlegi nullás helyőrző helyére. A helyi fejlesztés a helyőrzővel is működik, az éles deployhoz viszont a valódi azonosító kell.

### 1.2 Migrációk

```bash
npm run migrate:local    # helyi D1 (wrangler dev)
npm run migrate:remote   # éles D1 (deploy előtt)
```

### 1.3 Titkok

Négy érték kell. Ezek soha nem kerülnek a repóba.

| Név | Jelentés |
| :-- | :-- |
| `APNS_KEY_P8` | Az Apple `.p8` kulcs tartalma (a `\n` sortöréseket is elfogadja) |
| `APNS_KEY_ID` | A `.p8` kulcs 10 karakteres azonosítója (Key ID) |
| `APNS_TEAM_ID` | Az Apple Team ID (10 karakter), ez: `5M954A8QCJ` |
| `PUBLIC_BASE_URL` | A Worker nyilvános címe, pl. `https://noti-api.<alnev>.workers.dev` |

**Helyi fejlesztés:** másold le a mintát, és töltsd ki:

```bash
cp .dev.vars.example .dev.vars   # a .dev.vars git-ignored, ne commitold
```

**Éles környezet:** a titkokat a Wrangler tárolja:

```bash
npx wrangler secret put APNS_KEY_P8
npx wrangler secret put APNS_KEY_ID
npx wrangler secret put APNS_TEAM_ID
npx wrangler secret put PUBLIC_BASE_URL
```

Ha az APNs értékek hiányoznak, a webhook a kérésre akkor is `200 OK`-val válaszol, csak push nem megy ki (a backend ezt naplóba írja).

### 1.4 Tesztek és típusellenőrzés

```bash
npm test
npm run typecheck
```

### 1.5 Helyi futtatás és deploy

```bash
npm run dev       # wrangler dev, alapértelmezetten http://localhost:8787
npm run deploy    # éles deploy a Cloudflare-re
```

**Push-teszt helyben (valódi APNs-szel):** a `wrangler dev` HTTP/1.1-et használ kifelé, az APNs viszont HTTP/2-t vár. Erre való a `dev:push`, ugyanazt a Worker-kódot futtatja helyi D1-gyel:

```bash
npm run dev:push -- --port 8787 --persist .wrangler/state/v3 \
  --base-url http://192.168.1.20:8787 --key /path/to/AuthKey_<KEYID>.p8 --team-id <TEAM_ID>
```

A `--key` és `--team-id` opcionális (környezeti változóként: `APNS_KEY_FILE`, `APNS_TEAM_ID`). Kulcs nélkül a szerver ugyanúgy fut, csak a push-küldést hagyja ki, és naplózza. A kulcsot és a Team ID-t a script nem írja ki.

**Eszközcsoport (Phase 3) végpontok:** mind `X-Device-Secret`-et kér. `POST /v1/sync/pair-code` 8 karakteres, 5 percig érvényes kódot ad (`XXXX-XXXX`). `POST /v1/sync/claim` egyszer használható: `{"code": "..."}` body, IP-nként percenként legfeljebb 10 próbálkozás. `GET /v1/sync/devices` a csoport eszközeit listázza, csak nyilvános azonosítóval. `DELETE /v1/sync/devices/:id` leválaszt egy eszközt. A csatornák a csoport minden eszközéhez tartoznak, a változásokról a többi eszköz csendes (`content-available`) push-t kap.

Deploy előtt futtasd a `migrate:remote` parancsot, és ellenőrizd, hogy a `database_id` már a valódi érték.

### 1.6 Webhook-üzenetek

A csatorna webhook-címe `https://<worker>/h/<hook_token>`. Bármilyen formátum elfogadott (szöveg, JSON, form, üres kérés). A szolgáltatás felismeréséhez a kérés alakját nézzük; ismeretlen JSON-nál név + állapot alapján készül a cím (`backup ok`), a többi mező kártyán jelenik meg.

Három példa (`WEBHOOK` a csatorna címe):

```bash
# 1. Sima szöveg: az első sor a cím (legfeljebb 80 karakter), a többi a szöveg
curl -d "Deploy kész" "$WEBHOOK"

# 2. Egyszerű JSON
curl -H "Content-Type: application/json" \
  -d '{"title":"Mentés","message":"Kész","level":"green"}' "$WEBHOOK"

# 3. Saját kártya (a card mező a noti.card formátuma)
curl -H "Content-Type: application/json" -d '{
  "title": "Mentés",
  "subtitle": "NAS · éjszakai",
  "body": "Kész",
  "level": "green",
  "url": "https://nas.example/logs",
  "open_path": "/jobs/12",
  "card": {"template": "metric", "label": "SIZE", "value": "12.4 GB",
           "fields": [{"k": "duration", "v": "5 min 18 s"}]}
}' "$WEBHOOK"
```

Felismert küldők:

- NodeStats (régi és új alak): riasztás, helyreállás, offline; azonos szabály azonos értesítést cserél le
- WideAwake: alacsony akkumulátor, túlmelegedés, Wi-Fi elvesztése, időzítő, teszt
- Seerr / Overseerr / Jellyseerr: kérés, jóváhagyás, elérhető, elutasított, hiba, probléma-bejelentés
- Uptime Kuma: leállás, helyreállás, függőben
- GitHub: workflow_run, workflow_job (lépések), push, pull_request, issues, release
- Stripe: fizetés, számla, visszatérítés, előfizetés (az összeg a pénznem szerinti egységben)
- Sentry: hibariasztás, metrikariasztás
- Alertmanager és Grafana (`alerts` tömb)
- Home Assistant (`title`, `message`, `data.image`, `data.url`)
- Discord webhook (`embeds`, `content`) és Slack webhook (`text`, `attachments`, `blocks`)

Biztonság: képet csak `https` címről veszünk át, linket csak `http(s)` sémával. Az azonosítók, tokenek és titkok nem jelennek meg. A szöveg nem kerül adatbázisba. Egy push legfeljebb 4096 bájt.

## 2. Apple Developer beállítás

Ezeket a fiókodban kell létrehozni (developer.apple.com → Certificates, Identifiers & Profiles).

1. **App Group:** `group.com.baranyaigabor.noti.shared` (Identifiers → App Groups).
2. **App ID (app):** `com.baranyaigabor.noti`. Engedélyezd az **App Groups** és a **Push Notifications** képességet, és ha a portál felajánlja, a **Time Sensitive Notifications**-t is. Rendeld hozzá az App Groupot.
3. **App ID (Notification Service Extension):** `com.baranyaigabor.noti.NotificationService`. Engedélyezd az **App Groups**-ot, és rendeld hozzá ugyanazt az App Groupot.
4. **APNs kulcs:** Keys → új kulcs, pipáld be az **Apple Push Notifications service (APNs)**-t, majd töltsd le a `.p8` fájlt. **Csak egyszer tölthető le.** A Key ID-t írd fel, ez kell az `APNS_KEY_ID`-hez. A fájlt ne commitold (a `.gitignore` már kizárja a `*.p8`-at).
5. **Team ID:** `5M954A8QCJ`. Ez az `apple/Config.xcconfig`-ban van beállítva.

Az Xcode automatikus aláírást használ, a fenti azonosítókat a projekt az `apple/Config.xcconfig`-ból veszi.

## 3. Xcode projekt és ikon

```bash
cd apple
xcodegen generate                                  # létrehozza a Noti.xcodeproj-t (git-ignored)
open Noti.xcodeproj
```

Az AppIcon PNG-t a `scripts/generate-icons.sh` állítja elő az `assets/noti-icon.svg`-ből. A generált PNG a repóban van (`apple/Targets/iOSApp/Assets.xcassets/AppIcon.appiconset/AppIcon.png`). Újragenerálni csak a logó változásakor kell:

```bash
./scripts/generate-icons.sh
```

## 4. Helyi fejlesztés telefonnal a LAN-on

Éles backend helyett a saját géped Worker-ét használhatod, a telefon pedig ugyanazon a Wi-Fi-n érje el.

1. Indítsd a backendet: `cd backend && npm run dev`. Ez alapértelmezetten a `localhost` címen figyel. Ha a telefon nem éri el, indítsd így: `npx wrangler dev --ip 0.0.0.0`.
2. Keresd meg a Mac LAN-címét: `ipconfig getifaddr en0` (pl. `192.168.1.20`).
3. A `backend/.dev.vars` fájlba add meg, hogy a Worker milyen címen érhető el a telefonnak, hogy a létrehozott webhook linkek használhatóak legyenek:
   ```
   PUBLIC_BASE_URL="http://192.168.1.20:8787"
   ```
4. Az `apple/` mappában hozd létre a helyi konfigurációt:
   ```bash
   cp Config.local.xcconfig.example Config.local.xcconfig   # git-ignored
   ```
   és állítsd be a `NOTI_API_BASE_URL` értékét ugyanerre a címre (`http://192.168.1.20:8787`). Az `#include?` miatt ez felülírja az éles címet, a fájl nem kerül a repóba.
5. Futtasd `xcodegen generate` után az appot egy valódi iPhone-on. Első indításkor az iOS a helyi hálózat használatát kéri, engedélyezd.

Megjegyzés: a push kézbesítést valódi eszközön ellenőrizd, a szimulátor viselkedése eltérhet. A helyi `wrangler dev` HTTP/1.1-gyel küld kifelé, az APNs viszont HTTP/2-t vár, ezért a valódi push teszthez a kitett (deployolt) Worker kell. Debug build a sandbox APNs környezetet használja, Release build a production-t.

## 5. Tesztek

```bash
# Backend
cd backend && npm test && npm run typecheck

# NotiCore (Swift csomag)
cd apple/Packages/NotiCore && swift test

# iOS app és UI tesztek (szimulátor)
cd apple && xcodegen generate
xcodebuild -scheme Noti-iOS -destination 'platform=iOS Simulator,name=iPhone 16' test
```

A szimulátor nevét a saját Xcode-od alapján válaszd (`xcrun simctl list devices available`).

## 6. Adatvédelem

- Nincs fiók: az eszköz egy helyben generált, 64 karakteres `device_secret` kulccsal azonosítja magát, ami a Keychainben van.
- A backend nem menti el az értesítések szövegét. A kérés törzse legfeljebb 16 KB, az értesítésbe legfeljebb 2 KB kerül, és csak a push küldéséhez használja.
- Az adatbázisban a következők vannak: eszköz-azonosító, APNs token, csatornanevek, webhook-azonosítók és a snooze-időpontok.
- A 24 órás összesítő és az előzmények kizárólag a telefon App Group tárolójában vannak, a backend nem látja őket.
- A platform-szintű naplózás beállítása a `backend/wrangler.toml` `[observability]` szakaszában van.
