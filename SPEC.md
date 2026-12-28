# Project Specification: Noti — Minimalist Webhook Push Notifier

> **ORCHESTRATOR DIRECTIVE — READ FIRST**
> Ez a dokumentum a **Noti** teljes rendszerének (Közös Márkastílus + Assets + Cloudflare Backend + iOS + macOS + watchOS) egyetlen, végleges forrása (Single Source of Truth). Minden grafikai, architekturális, API- és szövegezési döntést ez a fájl rögzít.
>
> **GITHUB REPOSITORY:** `https://github.com/baranyaigabor/Noti.git`
>
> **KÖTELEZŐ VÉGREHAJTÁSI SORREND ÉS HARD STOP GATE:**
> 1. Először KIZÁRÓLAG a **Phase 0 (Repo & Brand Assets)**, a **Phase 1 (Cloudflare Backend)** és a **Phase 2 (Shared `NotiCore` + iOS iPhone App + Notification Service Extension)** feladatokat implementáld, teszteld és buildeld le.
> 2. A Phase 2 befejezése után **ÁLLJ MEG (HARD STOP)**, mutasd be a verifikációs eredményeket, és **NE KEZDJ BELE** a macOS vagy watchOS targetek implementálásába/buildelésébe, amíg a felhasználó kifejezetten jóvá nem hagyja az iPhone alkalmazást (pl. „rendben van az iPhone app”).
> 3. A **Phase 3 (macOS Menu Bar App + watchOS App + Multi-Device Sync)** kizárólag a felhasználói jóváhagyás után indulhat el.

---

## 1. Projekt áttekintés, GitHub repo és nem tárgyalható szabályok

### 1.1. Alapadatok
* **Alkalmazás neve:** `Noti`
* **GitHub Repository:** `https://github.com/baranyaigabor/Noti.git`
* **Alapértelmezett Bundle ID-k (egy helyről konfigurálható `apple/Config.xcconfig`-ban):**
  * iOS App: `com.baranyaigabor.noti`
  * iOS Notification Service Extension: `com.baranyaigabor.noti.NotificationService`
  * macOS App *(Phase 3)*: `com.baranyaigabor.noti.mac`
  * macOS Notification Service Extension *(Phase 3)*: `com.baranyaigabor.noti.mac.NotificationService`
  * watchOS App *(Phase 3)*: `com.baranyaigabor.noti.watchkitapp`
* **Közös App Group ID:** `group.com.baranyaigabor.noti.shared`

### 1.2. Git / Repository munkafolyamat
* Ha a munkakönyvtár még nem git repo, inicializáld vagy klónozd: `https://github.com/baranyaigabor/Noti.git`.
* Használj tiszta, konvencionális commitokat (`chore(assets): ...`, `feat(backend): ...`, `feat(core): ...`, `feat(ios): ...`, később `feat(macos): ...`, `feat(watchos): ...`).
* **Szigorú `.gitignore`:** `.dev.vars`, `*.p8`, `*.p12`, `*.cer`, `*.mobileprovision`, `node_modules/`, `.wrangler/`, `DerivedData/`, `.DS_Store`, `*.xcuserdata` soha nem kerülhetnek a repóba.

### 1.3. Termékcél és kemény megkötések (Non-Negotiable Constraints)
1. **Zéró bejelentkezés (Login-Free):** Nincs regisztráció, e-mail, jelszó, OAuth vagy felhasználói fiók. Minden eszköz egy lokálisan generált, 32 bájtos `device_secret` kulccsal (Apple Keychain) azonosítja magát.
2. **Kizárólag Apple platformok:** iOS (elsőként), majd jóváhagyás után macOS és watchOS. **Android és Windows TILOS / nem része a projektnek.**
3. **100% szervermentes (Örökre ingyenes Cloudflare tier):** Cloudflare Workers (TypeScript) + Cloudflare D1 (SQLite) + közvetlen Apple APNs (HTTP/2 + `.p8` ES256 JWT). Tilos külső push-szolgáltató (Firebase, OneSignal, Expo Push) vagy fix VPS használata.
4. **Golyóálló, azonnal válaszoló webhook végpont:** A publikus `/h/:hook_token` végpont a kérés beérkezése után **azonnal `200 OK` választ ad** (`ctx.waitUntil` háttérfeldolgozással), elfogad bármilyen payload formátumot (`text/plain`, `application/json`, `form-urlencoded`, üres `POST`/`GET`), törölt csatorna esetén pedig **`410 Gone`** státuszt ad vissza.
5. **Radikális minimalizmus:** Nincs tab bar, nincs fiókmenü, nincs bonyolult beállítási képernyő. Az alkalmazás lényege: **Csatorna hozzáadása -> Webhook link másolása -> Push értesítések fogadása -> Állapotjelzők (Zöld/Sárga/Piros) + 24 órás Összesítő + Snooze (Szundi) -> Csatorna törlése.**
6. **Zero-Retention Privacy:** A backend NEM menti el az értesítések szövegét/tartalmát adatbázisba. A 24 órás összesítő és az előzmények kizárólag az eszközök helyi App Group tárolójában (SwiftData/SQLite) tárolódnak.

---

## 2. Közös Márkastílus és Dizájnrendszer (Noti Brand Kit)

A **Noti** vizuális identitása a **QuotaWatch** esztétikáját viszi tovább minden Apple platformon: radikális OLED-fekete monokróm felület, szögletes-gépies betűtípusok, éles geometria, diszkrét technikai rács és kizárólag szemantikus célú zöld/sárga/piros állapotjelzők.

### 2.1. Márka Do & Don't szabályok
**DO (Kötelező):**
* Használj tiszta `#000000` OLED-fekete hátteret és éles `1 px` `#222222` kereteket.
* Használj szögletes, gépies geometriát (`cornerRadius: 0` vagy max `2 pt`; kiemelt paneleken és CTA gombokon opcionálisan `6 pt`-s 45°-os jobb felső saroklevágás, a logó karakterét idézve).
* A fő nézetek mögött jelenjen meg a rendkívül visszafogott `24×24 pt` technikai háttérrács (`#141414`, `1 px`).
* Minden számadat, számláló, időbélyeg, státuszbadge és webhook URL `JetBrains Mono` betűtípussal, fix szélességű számjegyekkel (`.monospacedDigit()`) jelenjen meg.
* Színeket (`#30D158`, `#FFD60A`, `#FF453A`) KIZÁRÓLAG állapotjelzésre (állapotpont, 24 órás összesítő szűrő, aktív Snooze, törlés megerősítése) használj.

**DON'T (Tilos):**
* TILOS lekerekített iOS-buborékokat (`cornerRadius >= 12`), pasztell kártyákat, üveg/blur (`.ultraThinMaterial`) háttereket, drop shadow-kat vagy színes színátmeneteket (gradient) használni.
* TILOS az alapértelmezett kék iOS tint színt meghagyni (minden interaktív accent alapból `#FFFFFF`, Snooze-nál `#FFD60A`, törlésnél `#FF453A`).
* TILOS dekoratív emojikat vagy marketing-szövegeket tenni a felületre — a hangnem száraz, mérnöki és tömör.

### 2.2. Színpaletta (Design Tokens)
| Token | Hex | Opacity / Megjegyzés | Szerep |
| :--- | :--- | :--- | :--- |
| `bg.primary` | `#000000` | 100% | Elsődleges háttér (OLED pure black) |
| `bg.elevated` | `#0A0A0A` | 100% | Kártyák, sheet-ek, macOS popover háttér |
| `bg.surfaceActive` | `#121212` | 100% | Lenyomott / hover sor háttér |
| `bg.gridLine` | `#141414` | 100% | `24×24 pt` 1 px technikai háttérrács |
| `border.subtle` | `#222222` | 100% | Alapértelmezett 1 px kártyakeret és elválasztó |
| `border.active` | `#3A3A3A` | 100% | Kiemelt / aktív szűrő vagy fókuszált input keret |
| `text.primary` | `#FFFFFF` | 100% | Címek, csatornanevek, fő ikonok |
| `text.secondary` | `#8A8A8A` | 100% | Webhook URL előnézet, időbélyeg, másodlagos szöveg |
| `text.muted` | `#525252` | 100% | Placeholder, tétlen/inaktív felirat |
| `action.primaryBg` | `#FFFFFF` | 100% | Elsődleges CTA gomb háttér |
| `action.primaryFg` | `#000000` | 100% | Elsődleges CTA gomb szöveg |
| `status.green` | `#30D158` | 100% (badge bg: 12%) | Állapot: Rendben / Info (`green`, `ok`, `info`) |
| `status.yellow` | `#FFD60A` | 100% (badge bg: 12%) | Állapot: Figyelmeztetés (`yellow`, `warn`) és aktív **Snooze** |
| `status.red` | `#FF453A` | 100% (badge bg: 12%) | Állapot: Kritikus / Hiba (`red`, `error`, `critical`) |
| `status.idle` | `#48484A` | 100% | Tétlen csatorna (még nem érkezett értesítés) |

### 2.3. Tipográfia (Becsomagolt Google Fonts — OFL)
A fontfájlokat a `NotiCore` Swift Package `Resources/Fonts/` mappájába kell letölteni/becsomagolni és induláskor regisztrálni (`CTFontManagerRegisterGraphicsFont` + `UIAppFonts` / `ATSApplicationFontsPath`), hogy mindhárom Apple platformon egységesen működjenek.

| Szerep | Betűtípus | Súlyok | Méret / Tracking (iOS alap) |
| :--- | :--- | :--- | :--- |
| **App fejléc / Brand** | `Chakra Petch` | Bold (700) | `20 pt`, `tracking: 1.8`, UPPERCASE (`NOTI`) |
| **Képernyőcím / Sheet cím** | `Chakra Petch` | SemiBold (600) | `18 pt`, `tracking: 0.6` |
| **Csatornanév / CTA gomb** | `Chakra Petch` | SemiBold (600) / Bold (700) | `16 pt` (lista) / `14 pt` UPPERCASE `tracking: 1.2` (gomb) |
| **Üzenettörzs** | `Chakra Petch` *(fallback: `Space Grotesk` / SF Pro)* | Regular (400) / Medium (500) | `14 pt`, 1–3 sor |
| **Összesítő számlálók** | `JetBrains Mono` | Bold (700) | `15 pt`, `.monospacedDigit()` |
| **Szekció / Státusz badge** | `JetBrains Mono` | Medium (500) | `11 pt`, `tracking: 1.2`, UPPERCASE (`24 ÓRA`, `SZUNDI`, `MÁSOLVA`) |
| **Webhook URL / curl / idő** | `JetBrains Mono` | Regular (400) | `12 pt`, line-height `1.35` |

### 2.4. Végleges Logó — SVG Source of Truth
A **Noti** logó egy kompakt, éles sarkú, tömör fehér üzenetikon tiszta OLED-fekete alapon: bal alsó sarkán éles gépies farok, jobb felső sarkán 45°-os technikai saroklevágás (chamfer), belsejében három rövidebb, egyenletesen elhelyezett, balra igazított vízszintes fekete üzenetcsík (a felső kettő azonos hosszúságú, az alsó rövidebb), tágas fehér belső margóval.

Az orchestratornak pontosan az alábbi két SVG fájlt kell mentenie az `assets/` mappába forrásként, ebből kell legenerálnia minden `AppIcon.appiconset` PNG-t (iOS, majd Phase 3-ban macOS és watchOS), és pontosan ezekből a koordinátákból kell felépítenie a SwiftUI `NotiLogoShape` (`eoFill: true`) vektort a `NotiCore`-ban.

#### A) App Icon SVG (`assets/noti-icon.svg` — 1024×1024 OLED fekete alapon)
```svg
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">
  <rect width="1024" height="1024" fill="#000000" />
  <path
    fill="#FFFFFF"
    fill-rule="evenodd"
    d="M276 296 H684 L748 360 V642 H458 L340 728 V642 H276 Z M340 364 H640 V406 H340 Z M340 448 H640 V490 H340 Z M340 532 H554 V574 H340 Z"
  />
</svg>
```

#### B) Átlátszó Szimbólum SVG (`assets/noti-mark.svg` — UI fejléc, üres állapot, macOS Menu Bar template ikon)
```svg
<svg xmlns="http://www.w3.org/2000/svg" viewBox="276 296 472 432" width="472" height="432">
  <path
    fill="currentColor"
    fill-rule="evenodd"
    d="M276 296 H684 L748 360 V642 H458 L340 728 V642 H276 Z M340 364 H640 V406 H340 Z M340 448 H640 V490 H340 Z M340 532 H554 V574 H340 Z"
  />
</svg>
```

#### C) SwiftUI `NotiLogoShape` megvalósítási elvárás
* A `NotiLogoShape: Shape` pontosan a `viewBox="276 296 472 432"` koordinátákat skálázza aránytartóan (`aspectRatio(472.0 / 432.0, contentMode: .fit)`) a kapott `CGRect`-re, és `FillStyle(eoFill: true)` kitöltéssel renderelődjön (vagy a `NotiLogoView` wrapper alkalmazza a `.fill(color, style: FillStyle(eoFill: true))` hívást).
* Az `assets/noti-icon.svg` fájlból az iOS `AppIcon.appiconset` `1024×1024` PNG (alfa csatorna nélkül, tiszta RGB `#000000` háttérrel — App Store követelmény!) automatikusan generálandó build/setup scripttel (`scripts/generate-icons.sh`, pl. `rsvg-convert` / `resvg` / `sips` segítségével).

### 2.5. Magyar UI szövegezés (Copy & Localization Table)
> **Módosítva 2026-12-28 (felhasználói döntés):** az app kizárólag angol, a telefon nyelvétől függetlenül. Az angol oszlop az érvényes, a magyar oszlop és a specifikáció többi magyar felirata csak a jelentést magyarázza.

Tömör, technikai feliratok (`Localizable.xcstrings`):

| Kulcs | Magyar (HU) | Angol (EN fallback) |
| :--- | :--- | :--- |
| `app.name` | `NOTI` | `NOTI` |
| `summary.24h` | `24 ÓRA` | `24H` |
| `empty.title` | `NINCS AKTÍV CSATORNA` | `NO ACTIVE CHANNELS` |
| `empty.subtitle` | `Adj hozzá egy csatornát, másold be a webhook linket, és azonnal érkeznek az értesítések.` | `Add a channel, copy the webhook URL, and start receiving instant push alerts.` |
| `action.newChannel` | `ÚJ CSATORNA` | `NEW CHANNEL` |
| `action.create` | `LÉTREHOZÁS` | `CREATE` |
| `action.copyUrl` | `LINK MÁSOLÁSA` | `COPY LINK` |
| `action.copyCurl` | `CURL MÁSOLÁSA` | `COPY CURL` |
| `action.copied` | `MÁSOLVA` | `COPIED` |
| `action.testPing` | `TESZT ÉRTESÍTÉS` | `SEND TEST` |
| `action.done` | `KÉSZ` | `DONE` |
| `action.snooze` | `SZUNDI` | `SNOOZE` |
| `action.delete` | `TÖRLÉS` | `DELETE` |
| `action.deleteChannel` | `CSATORNA TÖRLÉSE` | `DELETE CHANNEL` |
| `snooze.off` | `KI` | `OFF` |
| `snooze.15m` | `15P` | `15M` |
| `snooze.1h` | `1Ó` | `1H` |
| `snooze.8h` | `8Ó` | `8H` |
| `snooze.tomorrow` | `HOLNAP 08:00` | `TOMORROW 08:00` |
| `snooze.untilFormat` | `%@-IG` | `UNTIL %@` |
| `field.channelName` | `Csatorna neve (pl. Szerver, GitHub)` | `Channel name (e.g. Server, GitHub)` |
| `delete.confirmTitle` | `Csatorna törlése?` | `Delete channel?` |
| `delete.confirmBody` | `A webhook link végleg megszűnik (410 Gone), és nem érkezik több értesítés.` | `The webhook URL will be permanently revoked (410 Gone).` |
| `push.action.snooze15m` | `Szundi 15 perc` | `Snooze 15m` |
| `push.action.snooze1h` | `Szundi 1 óra` | `Snooze 1h` |
| `push.action.snooze8h` | `Szundi 8 óra` | `Snooze 8h` |

---

## 3. Repository struktúra (Monorepo)

Az Xcode projektfájl determinisztikus generálásához kötelező az **XcodeGen** (`project.yml`) használata, így elkerülhető a `.pbxproj` fájlok sérülése.

```text
Noti/                                 # https://github.com/baranyaigabor/Noti.git
├── SPEC.md
├── README.md                         # Setup & deploy útmutató (Cloudflare + Apple Developer)
├── .gitignore
├── assets/
│   ├── noti-icon.svg                 # 1024x1024 AppIcon forrás SVG (2.4/A)
│   └── noti-mark.svg                 # Átlátszó szimbólum forrás SVG (2.4/B)
├── scripts/
│   └── generate-icons.sh             # SVG -> AppIcon PNG generátor script
├── backend/                          # Cloudflare Worker + D1 (Phase 1)
│   ├── wrangler.toml
│   ├── .dev.vars.example
│   ├── package.json
│   ├── tsconfig.json
│   ├── migrations/
│   │   └── 0001_init.sql
│   ├── src/
│   │   ├── index.ts                  # Hono app + error handling + auth middleware
│   │   ├── routes/
│   │   │   ├── device.ts             # PUT /v1/device, PATCH /v1/device/snooze
│   │   │   ├── channels.ts           # GET/POST/DELETE /v1/channels, PATCH snooze
│   │   │   ├── sync.ts               # Phase 3 (LOCKED): Login-free eszközpárosítás
│   │   │   └── hook.ts               # POST/GET /h/:hook_token (publikus fogadó)
│   │   ├── services/
│   │   │   ├── apns.ts               # Direkt Apple APNs HTTP/2 + WebCrypto ES256 JWT
│   │   │   ├── parser.ts             # Mindenevő webhook payload parser
│   │   │   └── ratelimit.ts          # Csatornánkénti rate limit védelem
│   │   └── types.ts
│   └── test/
│       ├── parser.test.ts
│       └── routes.test.ts
└── apple/                            # Egységes Apple Workspace (Phase 2 & 3)
    ├── project.yml                   # XcodeGen konfiguráció (Phase 2: iOS+Ext; Phase 3: +macOS+watchOS)
    ├── Config.xcconfig               # Központi Bundle ID, Team ID, App Group, Backend URL
    ├── Packages/
    │   └── NotiCore/                 # Közös Swift Package (Swift 6, iOS 17+, macOS 14+, watchOS 10+)
    │       ├── Package.swift
    │       ├── Sources/NotiCore/
    │       │   ├── Resources/
    │       │   │   ├── Fonts/        # ChakraPetch-{Regular,Medium,SemiBold,Bold}.ttf, JetBrainsMono-{Regular,Medium,Bold}.ttf
    │       │   │   └── Localizable.xcstrings
    │       │   ├── Theme/
    │       │   │   ├── DesignTokens.swift
    │       │   │   ├── NotiFonts.swift
    │       │   │   ├── NotiLogoShape.swift
    │       │   │   ├── ChamferedShape.swift
    │       │   │   └── AmbientGridBackground.swift
    │       │   ├── Models/       # Channel, NotificationEvent, AlertLevel, SnoozePreset
    │       │   ├── Storage/      # KeychainStore, AppGroupStore (SwiftData/SQLite WAL)
    │       │   ├── Network/      # NotiAPIClient (async/await)
    │       │   └── Logic/        # SummaryAggregator, SnoozeCalculator
    │       └── Tests/NotiCoreTests/
    └── Targets/
        ├── iOSApp/                   # Phase 2: iPhone alkalmazás (+ AppIcon PNG)
        ├── NotificationService/      # Phase 2: UNNotificationServiceExtension (App Group mentés)
        ├── MacApp/                   # Phase 3 (LOCKED): macOS Menu Bar app
        └── WatchApp/                 # Phase 3 (LOCKED): watchOS app
```

---

## 4. Phase 1: Backend specifikáció (Cloudflare Workers + D1 + APNs)

### 4.1. Adatbázis séma (`backend/migrations/0001_init.sql`)
Már a Phase 1-ben többeszköz-képes (`channel_devices` kapcsolótáblával), így a Phase 3-as macOS és watchOS csatlakoztatása séma-migráció nélkül fog működni.

```sql
CREATE TABLE IF NOT EXISTS devices (
  device_secret TEXT PRIMARY KEY,              -- 32 byte hex (64 char, kliens generálja)
  platform TEXT NOT NULL CHECK (platform IN ('ios', 'macos', 'watchos')),
  apns_token TEXT NOT NULL,
  apns_env TEXT NOT NULL DEFAULT 'production' CHECK (apns_env IN ('production', 'sandbox')),
  bundle_id TEXT NOT NULL,
  global_snooze_until INTEGER,                 -- Unix timestamp (seconds), NULL = aktív
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS channels (
  hook_token TEXT PRIMARY KEY,                 -- 'wh_' + 32 byte random hex
  owner_device_secret TEXT NOT NULL,           -- Eredeti létrehozó
  name TEXT NOT NULL,
  snoozed_until INTEGER,                       -- Unix timestamp (seconds), NULL = aktív
  created_at INTEGER NOT NULL,
  FOREIGN KEY (owner_device_secret) REFERENCES devices(device_secret) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS channel_devices (
  hook_token TEXT NOT NULL,
  device_secret TEXT NOT NULL,
  added_at INTEGER NOT NULL,
  PRIMARY KEY (hook_token, device_secret),
  FOREIGN KEY (hook_token) REFERENCES channels(hook_token) ON DELETE CASCADE,
  FOREIGN KEY (device_secret) REFERENCES devices(device_secret) ON DELETE CASCADE
);

-- Phase 3 login-free párosításhoz (rövid életű, 5 perces kódok)
CREATE TABLE IF NOT EXISTS pair_codes (
  code TEXT PRIMARY KEY,                       -- 8 karakteres egyszer használatos kód
  source_device_secret TEXT NOT NULL,
  expires_at INTEGER NOT NULL,
  FOREIGN KEY (source_device_secret) REFERENCES devices(device_secret) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_channel_devices_device ON channel_devices(device_secret);
CREATE INDEX IF NOT EXISTS idx_channel_devices_hook ON channel_devices(hook_token);
```

### 4.2. Hitelesítés
* Minden `/v1/*` végpont megköveteli az `X-Device-Secret: <64-char-hex>` HTTP fejlécet (regex validáció: `/^[a-f0-9]{64}$/i`, hiány/hiba esetén `401 Unauthorized`).
* A `/h/:hook_token` végpont publikus — maga a 256-bites entrópiájú `hook_token` (`wh_` + 64 hex karakter) a hitelesítő kulcs.

### 4.3. API Végpontok

#### 1. Eszköz regisztráció / APNs token frissítés
`PUT /v1/device`
```json
// Request
{
  "platform": "ios",
  "apns_token": "a1b2c3d4...",
  "apns_env": "sandbox",
  "bundle_id": "com.baranyaigabor.noti"
}
// Response 200 OK
{ "ok": true, "global_snooze_until": null }
```
*Upsert viselkedés:* Ha még nem létezik a `device_secret`, beszúrja; ha létezik, frissíti az `apns_token`, `apns_env`, `bundle_id` és `updated_at` mezőket, megőrizve a `global_snooze_until` értéket.

#### 2. Globális Snooze állítása
`PATCH /v1/device/snooze`
```json
// Request (until_unix: null = feloldás)
{ "until_unix": 1766950000 }
// Response 200 OK
{ "ok": true, "global_snooze_until": 1766950000 }
```

#### 3. Csatornák listázása
`GET /v1/channels`
```json
// Response 200 OK
{
  "channels": [
    {
      "hook_token": "wh_9f8a7b...",
      "webhook_url": "https://<worker-host>/h/wh_9f8a7b...",
      "name": "Prod Szerver",
      "snoozed_until": null,
      "created_at": 1766900000
    }
  ]
}
```

#### 4. Új csatorna létrehozása
`POST /v1/channels`
```json
// Request
{ "name": "Prod Szerver" }
// Response 201 Created
{
  "hook_token": "wh_9f8a7b...",
  "webhook_url": "https://<worker-host>/h/wh_9f8a7b...",
  "name": "Prod Szerver",
  "snoozed_until": null,
  "created_at": 1766900000
}
```
*Validáció:* `name` trimmelve 1–64 karakter. Generál `wh_` + 32 byte random hex tokent (`crypto.getRandomValues`), tranzakcióban beszúrja a `channels` és a `channel_devices` táblákba. Ha a `devices` táblában még nincs regisztrálva az eszköz (pl. szimulátoron APNs token nélkül), engedje létrehozni egy placeholder/üres tokennel történő implicit `PUT /v1/device` támogatással vagy egyértelmű `409 Device Not Registered` kezeléssel — **preferált: `PUT /v1/device` elfogad üres `apns_token`-t szimulátor teszteléshez, de APNs küldést csak valid hex tokenre indít.**

#### 5. Csatorna Snooze állítása
`PATCH /v1/channels/:hook_token/snooze`
```json
// Request (until_unix: null = feloldás)
{ "until_unix": 1766950000 }
// Response 200 OK
{ "ok": true, "hook_token": "wh_9f8a7b...", "snoozed_until": 1766950000 }
```
*Jogosultság:* Csak a csatornához kapcsolt `device_secret` hívhatja (különben `404 Not Found`).

#### 6. Csatorna végleges törlése
`DELETE /v1/channels/:hook_token`
* Ellenőrzi, hogy a `device_secret` hozzá van-e rendelve a csatornához.
* Törli a sort a `channels` táblából (CASCADE törli a `channel_devices`-ből is).
* Response: `200 OK` `{ "deleted": true }`.

#### 7. Publikus Webhook Fogadó (CORE)
`POST /h/:hook_token` és `GET /h/:hook_token`
* **Ha a `hook_token` nem létezik:** Azonnal **`410 Gone`** `{ "error": "channel_deleted_or_invalid" }`.
* **Ha létezik:**
  1. Ellenőrzi a csatorna rate-limitjét (max 60 kérés / perc csatornánként; túllépésnél `429 Too Many Requests` + `Retry-After` fejléc).
  2. Beolvassa a request body-t (max 16 KB, értesítésbe max 2 KB csonkolva) és a query paramétereket.
  3. **AZONNAL visszaad `200 OK` `{ "ok": true }` választ**, miközben a tényleges APNs küldést **`ctx.waitUntil(...)`** blokkban futtatja le a háttérben.
  4. **Háttérfeladat (`waitUntil`):**
     * Ha `channels.snoozed_until > now`, a push küldés **kihagyásra kerül** (a küldő továbbra is `200 OK`-t kapott).
     * Lekéri a `channel_devices` + `devices` táblákból az összes csatlakoztatott eszközt, ahol `devices.apns_token != ''` ÉS `(devices.global_snooze_until IS NULL OR devices.global_snooze_until <= now)`.
     * Párhuzamosan elküldi az APNs push-t minden aktív eszközre.
     * Ha az Apple APNs `410 Unregistered` vagy `400 BadDeviceToken` hibát ad vissza egy eszközre, kiüríti/törli az érvénytelen `apns_token`-t.

### 4.4. Mindenevő Payload Parser (`backend/src/services/parser.ts`)
Soha nem dobhat `400` hibát ismeretlen vagy hibás body formátum miatt.

1. **Level (Állapotjelző) feloldása:**
   * Query param (`?level=red`) VAGY JSON mezők (`level`, `status`, `severity`, `state`).
   * Normalizálás (case-insensitive):
     * `red`, `error`, `err`, `critical`, `crit`, `fatal`, `alert`, `firing`, `down`, `fail`, `failed` -> **`red`**
     * `yellow`, `warn`, `warning`, `degraded`, `pending` -> **`yellow`**
     * `green`, `ok`, `info`, `success`, `resolved`, `up` vagy bármi más / hiányzó -> **`green`**
2. **Title & Body kinyerése:**
   * **`application/json`** (hibás JSON esetén fallback `text/plain`-re):
     * Standard mezők: `title` / `subject` / `event` (fallback: csatornanév) és `body` / `message` / `text` / `content` / `description`.
     * Külső szolgáltatók felismerése:
       * **GitHub:** `repository.full_name` + `head_commit.message` vagy `pull_request.title` / `issue.title`.
       * **Grafana:** `title` + `message` + `state` -> level (`alerting` = `red`, `ok` = `green`).
       * **Uptime Kuma:** `monitor.name` + `msg` + `heartbeat.status` (`0` = `red`, `1` = `green`).
       * **Ismeretlen JSON:** Tömörített, olvasható `kulcs: érték` összefoglaló (max 240 karakter).
   * **`text/plain`:** `title` = `?title` vagy csatornanév, `body` = nyers szöveg (trim, max 500 karakter).
   * **`application/x-www-form-urlencoded`:** `title` / `message` / `body` / `text` mezők kiolvasása.
   * **Üres body / `GET` kérés:** `title` = `?title` vagy csatornanév, `body` = `?body` / `?message` / `?msg` vagy `"Webhook esemény érkezett."`.
3. **Opcionális URL:** Kiolvassa a JSON `url` / `link` / `click_url` vagy query `?url=` mezőt (kizárólag `http://` vagy `https://` séma engedélyezett, minden más eldobva).

### 4.5. Direkt Apple APNs kliens (`backend/src/services/apns.ts`)
* **Titkosítás / Aláírás:** Kizárólag Web Crypto API (`crypto.subtle.importKey` PKCS8 + ECDSA P-256 SHA-256) a `.p8` kulcsból készített ES256 JWT-hez (raw IEEE P1363 64-byte aláírás base64url kódolva).
* **JWT Cache:** A generált JWT tokent modul-szinten (in-memory) 45 percig cache-eli (Apple szabály: max 60 perc élettartam, tilos 20 percnél gyakrabban újat generálni).
* **APNs Endpointok:**
  * `production`: `https://api.push.apple.com/3/device/{apns_token}`
  * `sandbox`: `https://api.sandbox.push.apple.com/3/device/{apns_token}`
* **Fejlécek:** `authorization: bearer <jwt>`, `apns-topic: <device.bundle_id>`, `apns-push-type: alert`, `apns-priority: 10`.
* **APNs Payload formátum:**
```json
{
  "aps": {
    "alert": {
      "title": "Prod Szerver",
      "body": "Kapcsolat megszakadt (timeout)."
    },
    "sound": "default",
    "mutable-content": 1,
    "category": "NOTI_ALERT",
    "interruption-level": "time-sensitive"
  },
  "noti": {
    "event_id": "uuid-v4",
    "hook_token": "wh_9f8a7b...",
    "channel_name": "Prod Szerver",
    "level": "red",
    "url": "https://example.com/logs",
    "sent_at": 1766900123
  }
}
```
*Megjegyzés:* `interruption-level` értéke `"time-sensitive"` ha `level === "red"`, egyébként `"active"`.

### 4.6. Cloudflare Secrets & Konfiguráció (`backend/wrangler.toml`, `.dev.vars.example`)
* `APNS_KEY_P8` — Apple Developer `.p8` fájl tartalma (multiline vagy `\n`-nel escape-elve, a kód mindkettőt kezelje)
* `APNS_KEY_ID` — 10 karakteres Apple Key ID
* `APNS_TEAM_ID` — 10 karakteres Apple Team ID
* `PUBLIC_BASE_URL` — pl. `https://noti-api.<user>.workers.dev`

---

## 5. Phase 2: Shared `NotiCore` + iOS App (iPhone) — ELSŐ KÖTELEZŐ DELIVERABLE

### 5.1. Közös csomag (`apple/Packages/NotiCore`)
Minden üzleti logika, modell, dizájntoken, egyedi betűtípus, logó-vektor, tárolás és hálózati kód itt él, hogy a Phase 3 (macOS, watchOS) 100%-ban újrafelhasználhassa.

* **App Group:** `group.com.baranyaigabor.noti.shared` (`Config.xcconfig`-ból beolvasva).
* **Theme:**
  * `DesignTokens.swift`: a 2.2-es táblázat összes hex színe és spacing/border konstansa.
  * `NotiFonts.swift`: `Chakra Petch` és `JetBrains Mono` betöltése a package bundle-ből + szemantikus SwiftUI font helper-ek.
  * `NotiLogoShape.swift`: a 2.4/B SVG koordinátáinak pontos SwiftUI `Shape` implementációja (`eoFill: true`).
  * `ChamferedShape.swift`: opcionális `45°` jobb felső saroklevágású téglalap `Shape` (a kiemelt gombokhoz/panelekhez).
  * `AmbientGridBackground.swift`: `Canvas`-alapú ultragyors `#000000` háttér `24×24 pt` `#141414` 1 px ráccsal.
* **KeychainStore:**
  * Első indításkor generál egy 32 bájtos (64 hex karakter) `device_secret`-et (`SecRandomCopyBytes`), és elmenti a Keychain-be (`kSecAttrAccessibleAfterFirstUnlock`, közös Keychain Access Group opcióval).
* **Lokális tárolás (`AppGroupStore` — SwiftData vagy SQLite WAL):**
  * `LocalChannel`: `hookToken` (PK), `name`, `webhookURL`, `snoozedUntil`, `lastLevel` (`idle|green|yellow|red`), `lastMessage`, `lastEventAt`, `createdAt`.
  * `LocalEvent`: `id` (UUID), `hookToken`, `channelName`, `level` (`green|yellow|red`), `title`, `body`, `url`, `receivedAt`, `isRead`.
  * **Automatikus tisztítás:** Lokálisan csatornánként max. 100 esemény vagy 30 nap megőrzése.
  * **Frissítés jelzése:** App foregroundba lépésekor (`scenePhase == .active`) újraolvassa az App Group tárolót, hogy a Notification Service Extension által mentett új események azonnal megjelenjenek.
* **SummaryAggregator:**
  * Kiszámolja az elmúlt **24 óra** eseményeinek darabszámát szintenként: `(redCount, yellowCount, greenCount, totalCount)`.
  * Támogatja a szűrést állapot szerint (`all | red | yellow | green`).
* **SnoozeCalculator:**
  * Előre definiált opciók: `15 perc` (`+900s`), `1 óra` (`+3600s`), `8 óra` (`+28800s`), `Holnap 08:00` (következő helyi 08:00), `Ki` (`nil`).

### 5.2. Notification Service Extension (`apple/Targets/NotificationService`)
* Minden `mutable-content: 1` flaggel érkező APNs értesítést elfog még megjelenítés előtt.
* Kiolvassa a `noti` dictionary-t (`event_id`, `hook_token`, `channel_name`, `level`, `url`, `sent_at`).
* Közvetlenül beírja a `LocalEvent`-et és frissíti a `LocalChannel` (`lastLevel`, `lastMessage`, `lastEventAt`) rekordot a közös App Group tárolóban.
* **Eredmény:** A 24 órás értesítés-összesítő és a csatorna állapotpontja akkor is 100%-ig pontos, ha a felhasználó a zárképernyőről törli az értesítést az app megnyitása nélkül.

### 5.3. Interaktív Push Értesítés (Zárképernyős Snooze)
Az iOS app induláskor regisztrálja a `NOTI_ALERT` kategóriát (`UNNotificationCategory`):
* `SNOOZE_15M` — „Szundi 15 perc”
* `SNOOZE_1H` — „Szundi 1 óra”
* `SNOOZE_8H` — „Szundi 8 óra”

Hosszú nyomásra kiválasztva a `UNUserNotificationCenterDelegate` a háttérben meghívja a `PATCH /v1/channels/:hook_token/snooze` végpontot, és frissíti a lokális tárolót az app megnyitása nélkül. Értesítésre koppintva, ha van `url`, megnyitja Safariban; egyébként a megfelelő `ChannelDetailView`-ra navigál.

### 5.4. iOS Felhasználói felület (3 nézet, 100% Noti Brand Kit)

#### Nézet 1: Főképernyő (`ChannelListView`)
* **Háttér:** Pure `#000000` + `AmbientGridBackground`.
* **Fejléc:** Bal oldalon `NotiLogoShape` (`20×18 pt`, `#FFFFFF`) + `NOTI` (`Chakra Petch Bold`, `tracking: 1.8`), jobb oldalon:
  * **Globális Snooze gomb:** éles keretes gomb; ha aktív, `#FFD60A` keret/szöveg + hátralévő idő (`JetBrains Mono`), koppintásra gyors választó sheet/menü (`KI`, `15P`, `1Ó`, `8Ó`, `HOLNAP 08:00`).
  * **`+` gomb:** éles sarkú fehér gomb fekete `+` ikonnal.
* **Értesítés Összesítő sáv (Summary Header):**
  * `1 px` `#222222` keretes `#0A0A0A` doboz a lista felett.
  * Bal oldalon `24 ÓRA` (`JetBrains Mono Medium`, `#8A8A8A`), jobbra három kattintható szűrő-számláló (`JetBrains Mono Bold`):
    * Piros (`#FF453A`) pont + darabszám
    * Sárga (`#FFD60A`) pont + darabszám
    * Zöld (`#30D158`) pont + darabszám
  * Bármelyikre koppintva szűr az adott szintre (aktív szűrő: kiemelt színes `1 px` keret + 12%-os háttértint); ismételt koppintásra visszaáll az összesre.
* **Csatornalista:**
  * Üres állapot: `NotiLogoShape` (`48×44 pt`), `NINCS AKTÍV CSATORNA`, rövid magyarázat és fehér `ÚJ CSATORNA` gomb.
  * Minden csatornakártya (`#0A0A0A`, `1 px` `#222222` keret, éles sarok):
    * Bal szél: **8×8 pt állapotpont** (`#30D158` / `#FFD60A` / `#FF453A` / `#48484A`).
    * Közép: **Csatornanév** (`Chakra Petch SemiBold`, `#FFFFFF`), alatta 1 sorban a **legutóbbi értesítés szövege** (vagy ha üres, a rövidített webhook URL `JetBrains Mono` `#8A8A8A` színnel). Aktív szundi esetén apró `#FFD60A` badge (`14:30-IG`).
    * Jobb szél: **1-koppintásos másolás gomb** (haptikus visszajelzés + 1.5s `MÁSOLVA` / pipa állapot).
  * **Swipe műveletek (balra húzás):**
    * `SZUNDI` (`#FFD60A` -> gyors időválasztó).
    * `TÖRLÉS` (`#FF453A` -> megerősítő alert -> `DELETE /v1/channels/:hook_token`).

#### Nézet 2: Új csatorna (`CreateChannelSheet`)
* Éles sarkú, `#0A0A0A` háttérű sheet (`#222222` felső elválasztó).
* 1. lépés: Autofókuszos szövegmező (`Csatorna neve`) + fehér `LÉTREHOZÁS` gomb (fekete szöveg, `Chakra Petch Bold`).
* 2. lépés (létrehozás után azonnal):
  * Generált teljes webhook URL egy `1 px` `#222222` keretes `#000000` `JetBrains Mono` dobozban.
  * **LINK MÁSOLÁSA** (elsődleges fehér gomb) + **TESZT ÉRTESÍTÉS** (`1 px` keretes gomb, amely tényleges `POST` kérést küld az új webhook URL-re `{"level":"green","title":"Noti","body":"Teszt értesítés sikeres."}` tartalommal).
  * `KÉSZ` gomb a bezáráshoz.

#### Nézet 3: Csatorna részletek (`ChannelDetailView`)
* **Webhook URL blokk:** Teljes URL (`JetBrains Mono`) + `LINK MÁSOLÁSA` és `CURL MÁSOLÁSA` (kész egy soros `curl -X POST ...` parancs a vágólapra).
* **Snooze vezérlő:** Szögletes chip-sor (`KI`, `15P`, `1Ó`, `8Ó`, `HOLNAP 08:00`). Aktív állapotban `#FFD60A` keret, 12% sárga háttértint és `#FFD60A` szöveg.
* **Legutóbbi értesítések (lokális napló):** Időrendi lista az App Group tárolóból — 8 pt állapotpont, cím (`Chakra Petch`), törzsszöveg, relatív idő (`JetBrains Mono`). Ha van `url`, apró nyíl ikon és koppintásra megnyitás Safariban.
* Alul: diszkrét, `1 px` keretes `CSATORNA TÖRLÉSE` gomb (megerősítő alerttel).

---

## 6. HARD STOP GATE — Kötelező ellenőrzési és jóváhagyási pont

> **ORCHESTRATOR STOP CONDITION**
> Mielőtt a Phase 3-hoz nyúlnál, az alábbi feltételeknek **100%-ban teljesülniük kell**, és várnod kell a felhasználó kifejezett jóváhagyására:

### Phase 0 + Phase 1 + Phase 2 Verification Checklist
1. **Brand Assets & Icons:** `assets/noti-icon.svg` és `assets/noti-mark.svg` pontosan a 2.4 pont alapján mentve; az iOS `AppIcon.appiconset` `1024×1024` RGB PNG (alfa nélkül) legenerálva és bekötve.
2. **Backend tesztek:** `npm test` 100% zöld (parser tesztek minden payload típusra + GitHub/Grafana/Uptime Kuma + level normalizálás + `200 OK` / `410 Gone` / `429` / snooze elnyomás tesztek).
3. **Backend lokális futtatás:** `wrangler d1 migrations apply --local` és `wrangler dev` hiba nélkül indul, `curl`-lel igazolt a teljes életciklus (`PUT /v1/device` -> `POST /v1/channels` -> `POST /h/:token` -> `PATCH snooze` -> `DELETE` -> `410 Gone`).
4. **`NotiCore` tesztek:** `swift test` 100% zöld (`SummaryAggregator`, `SnoozeCalculator`, `NotiAPIClient` mock tesztek, `Chakra Petch` + `JetBrains Mono` font-betöltés ellenőrzése).
5. **iOS build:** `xcodegen generate` sikeres; `xcodebuild -scheme Noti-iOS -destination 'generic/platform=iOS Simulator' build` 0 hiba és 0 kritikus figyelmeztetés.
6. **Notification Service Extension:** Helyesen beágyazva az iOS app bundle-be, közös App Group + Push Notifications + Time-Sensitive entitlementtel.
7. **Jelentés és MEGÁLLÁS:** Adj rövid, tárgyilagos összefoglalót a kész backendről és iPhone appról (a `.dev.vars` és Apple Developer `.p8` beállítási lépésekkel), majd **ÁLLJ MEG**, és várd meg a felhasználó jóváhagyását a Phase 3 (macOS + watchOS) elindítása előtt.

---

## 7. Phase 3: macOS & watchOS (LOCKED — Csak jóváhagyás után!)

> **Jóváhagyva 2026-12-28.** A felhasználóval egyeztetett eltérések (közös eszközcsoport, leválasztás, QR-kód helyett beírható kód) a `docs/CONTRACT-PHASE3.md` fájlban vannak, és felülírják ezt a fejezetet.

### 7.1. Login nélküli többeszközös szinkron (`backend/src/routes/sync.ts`)
Hogy ugyanazok a webhookok egyszerre csipogjanak iPhone-on, Mac-en és Apple Watch-on is fiók nélkül:
* **Párosítási folyamat (iPhone -> Mac):**
  1. `POST /v1/sync/pair-code` (iPhone hívja): generál egy 8 karakteres (`XXXX-XXXX`), 5 percig érvényes egyszer használatos kódot a `pair_codes` táblába (QR-kódként és szövegként is megjelenik az iPhone-on egy diszkrét *„Eszköz csatlakoztatása”* sheet-en).
  2. `POST /v1/sync/claim` (Mac hívja a saját `X-Device-Secret`-jével + `{ "code": "ABCD-1234" }`): a backend bemásolja a forrás eszköz összes csatornáját a `channel_devices` táblába a Mac `device_secret`-jéhez, törli az elhasznált kódot, és visszaadja a teljes csatornalistát.
  3. Innentől minden beérkező webhook egyszerre megy ki APNs-en iPhone-ra, Mac-re és Watch-ra.
* **Apple Watch szinkron:** A watchOS app `WatchConnectivity` (`WCSession.updateApplicationContext`) útján automatikusan összekapcsolódik az iPhone csatornáival párosítási kód beírása nélkül, és saját `watchos` APNs tokent regisztrál.

### 7.2. macOS Menu Bar App (`apple/Targets/MacApp`)
* **Típus:** Tiszta Menu Bar segédprogram (`LSUIElement = true`, nincs Dock ikon, nincs főablak).
* **Menu Bar ikon:** Monokróm `NotiLogoShape` (`assets/noti-mark.svg`) template ikon; ha van olvasatlan **piros** értesítés, apró `#FF453A` állapotpont, ha **sárga**, `#FFD60A` állapotpont jelenik meg rajta.
* **Popover (`360 × 480 pt`, `#000000` háttér + `AmbientGridBackground`, `#222222` 1 px keret, `Chakra Petch` + `JetBrains Mono`):**
  * Felül: 24 órás **Összesítő sáv** (Piros / Sárga / Zöld szűrők) + **Globális Snooze** + **`+` gomb**.
  * Középen: **Csatornalista** (8 pt állapotpont, név, utolsó üzenet, 1-kattintásos **Másolás**, jobb klikk / hover menü: *Teszt küldése*, *Szundi*, *Törlés*).
  * Alul: diszkrét footer sor — *Párosítás iPhone-nal*, *Indítás bejelentkezéskor* (`SMAppService.mainApp`), *Kilépés*.
* **Értesítések:** Natív macOS APNs + macOS Notification Service Extension (lokális App Group naplózás). Kattintásra megnyitja a payload `url`-jét az alapértelmezett böngészőben.

### 7.3. watchOS App (`apple/Targets/WatchApp`)
* **UI:** Pure `#000000` OLED dizájn (`Chakra Petch` + `JetBrains Mono`), Digital Crown görgetésre optimalizálva, AppIcon az `assets/noti-icon.svg`-ből generálva.
* **Főképernyő:**
  * Tetején kompakt 24 órás **Összesítő** (`● 2  ● 1  ● 9`) és **Globális Snooze** gomb.
  * Alatta a **Csatornalista** (8 pt állapotpont, csatornanév, legutóbbi üzenet).
  * Csatornára koppintva: legutóbbi 10 értesítés + gyors **Szundi** gombok (`15P`, `1Ó`, `8Ó`) + **Törlés** gomb.
* **Push támogatás:** Önálló watchOS APNs regisztráció (Wi-Fi/LTE módban is működik iPhone nélkül) + interaktív `NOTI_ALERT` csuklós Snooze gombok.
* **Complication (opcionális bónusz):** Minimalista WidgetKit complication a számlapra a 24 órás piros/sárga/zöld darabszámmal.

---

## 8. Orchestrator feladatbontás (Execution Plan)

```text
[PHASE 0 — REPO & BRAND ASSETS SETUP]
  T0.1  Git repo inicializálása / remote beállítása (https://github.com/baranyaigabor/Noti.git) + .gitignore + könyvtárszerkezet
  T0.2  assets/noti-icon.svg és assets/noti-mark.svg mentése (2.4 pont) + scripts/generate-icons.sh létrehozása + iOS AppIcon 1024x1024 RGB PNG generálása
  T0.3  Google Fonts (Chakra Petch & JetBrains Mono OFL .ttf) beszerzése és elhelyezése a NotiCore/Resources/Fonts mappában

[PHASE 1 — BACKEND]
  T1.1  Cloudflare Worker + TypeScript + Hono + Wrangler projekt inicializálása (wrangler.toml, .dev.vars.example)
  T1.2  D1 séma (0001_init.sql) és lokális migráció
  T1.3  Mindenevő webhook payload parser (text, JSON, form, GET, GitHub/Grafana/Uptime Kuma, level normalizálás) + unit tesztek (parser.test.ts)
  T1.4  Direkt Apple APNs kliens (WebCrypto ES256 .p8 JWT + 45p cache + HTTP/2 fetch + time-sensitive + 410 cleanup)
  T1.5  API végpontok (/v1/device, /v1/device/snooze, /v1/channels, /v1/channels/:id/snooze, /h/:token + waitUntil)
  T1.6  Csatornánkénti rate limiting (60/perc) + integrációs tesztek (routes.test.ts) + lokális curl verifikáció

[PHASE 2 — SHARED CORE & iOS APP]
  T2.1  NotiCore Swift Package (DesignTokens, NotiFonts, NotiLogoShape, ChamferedShape, AmbientGridBackground, Localizable.xcstrings, Models, KeychainStore, AppGroupStore, NotiAPIClient, SummaryAggregator, SnoozeCalculator) + Swift tesztek
  T2.2  XcodeGen (apple/project.yml) + apple/Config.xcconfig beállítása iOSApp + NotificationService targetekre (App Groups, Push Notifications, Time-Sensitive, AppIcon)
  T2.3  NotificationService Extension implementálása (mutable-content -> App Group mentés + csatorna státusz frissítése)
  T2.4  iOS App lifecycle (APNs regisztráció, NOTI_ALERT kategória, háttér Snooze action handler, foreground sync)
  T2.5  iOS UI implementálása (ChannelListView + 24h Summary Header + Global Snooze, CreateChannelSheet + Test Ping, ChannelDetailView + curl copy)
  T2.6  Teljes build & verifikáció (swift test + xcodegen + xcodebuild iOS Simulator + Extension ellenőrzés)

[>>> HARD STOP GATE: JELENTÉS ÉS VÁRAKOZÁS A FELHASZNÁLÓI JÓVÁHAGYÁSRA <<<]

[PHASE 3 — macOS & watchOS (CSAK JÓVÁHAGYÁS UTÁN)]
  T3.1  Backend sync végpontok (/v1/sync/pair-code, /v1/sync/claim) + tesztek
  T3.2  iOS app bővítése a párosítási QR/kód sheet-tel + WatchConnectivity bridge
  T3.3  XcodeGen bővítése MacApp (+ macOS NotificationService) és WatchApp targetekkel (+ AppIconok az SVG-ből)
  T3.4  macOS Menu Bar app implementálása (LSUIElement, NotiLogoShape template ikon + R/Y dot, Popover, SMAppService, Pair flow)
  T3.5  watchOS app implementálása (Summary, Channel list, Snooze, Delete, Standalone APNs, optional Complication)
  T3.6  Teljes 3-platformos build & verifikáció (iOS + macOS + watchOS)
```

---

## 9. Kódminőségi elvárások
* **Backend:** TypeScript `strict: true`, zéró Node-specifikus polyfill (tiszta Cloudflare Workers runtime), minden hiba strukturált JSON-ban.
* **Apple:** Swift 6 concurrency (`Sendable`, `@MainActor` a UI-n), nulla force-unwrap (`!`), SwiftUI `#Preview` minden fő nézethez, tiszta `@Observable` state management.
* **Konfiguráció:** A `Bundle ID`, `Team ID`, `App Group ID` és `Backend Base URL` kizárólag az `apple/Config.xcconfig` és `apple/project.yml` fájlokban éljenek — tilos őket szétszórva hardcode-olni a forráskódban.
