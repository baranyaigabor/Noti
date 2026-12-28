![Noti — Self-hosted webhook push notifications for iPhone, Mac, and Apple Watch](docs/images/header.png)

Noti turns incoming HTTP webhooks into structured push notifications on iPhone, Mac, and Apple Watch. You create a channel in the app, copy its webhook URL, and point any service or script at it.

![Four real Noti notification cards rendered in SwiftUI: NodeStats CPU metric, Sentry error code frame, deploy progress steps, and custom backup key-value data](docs/images/cards-hero.png)

## Send a notification

Every channel has a unique URL at `https://<your-worker>/h/<hook_token>`. Send plain text, form data, a known service webhook, or JSON:

```bash
curl -H "Content-Type: application/json" \
  -d '{
    "title": "Backup finished",
    "subtitle": "NAS · nightly",
    "body": "Completed without errors",
    "level": "green",
    "card": {
      "template": "metric",
      "label": "SIZE",
      "value": "12.4 GB",
      "fields": [{"k": "duration", "v": "5 min 18 s"}]
    }
  }' \
  "https://<your-worker>/h/<hook_token>"
```

The endpoint returns `200 OK` immediately and dispatches the push in the background. On your devices, Noti renders a status-colored card with the metric, fields, and quick snooze actions; raw JSON is never shown.

## What it understands

The Worker inspects incoming payloads in order and maps them to one of ten card templates (`metric`, `status`, `progress`, `amount`, `message`, `error`, `image`, `media`, `data`, `text`). See [docs/CONTRACT-RICH.md](docs/CONTRACT-RICH.md) for the full payload schema.

| Sender | Events recognised | Templates |
| :--- | :--- | :--- |
| Custom `card` JSON | Any script using the `noti.card` contract | All 10 templates |
| NodeStats | Alerts, recovery, offline (collapses per rule) | `metric`, `status` |
| WideAwake | Battery, thermal state, Wi-Fi loss, timer, test | `metric`, `status`, `text`, `data` |
| Seerr / Overseerr / Jellyseerr | Requests, approvals, availability, issues | `media`, `message` |
| Uptime Kuma | Down, up, pending | `status` |
| GitHub | `workflow_run`, `workflow_job`, `push`, `pull_request`, `issues`, `release` | `progress`, `status`, `message`, `text`, `data` |
| Stripe | Payments, invoices, refunds, subscriptions | `amount`, `data`, `text` |
| Sentry | Error alerts with code frame, metric alerts | `error`, `status` |
| Alertmanager / Grafana | `alerts` payloads | `status` |
| Home Assistant | `title`, `message`, `data.image`, `data.url` | `image`, `message` |
| Discord / Slack webhooks | `embeds`, `content`, `text`, `attachments`, `blocks` | `image`, `media`, `data`, `text` |
| Any other payload | Unknown JSON, form data, or plain text | `data`, `text` |

## Apple apps

![Noti across iPhone, Mac, and Apple Watch showing real rendered notification cards](docs/images/devices.png)

- **iPhone (iOS 17+):** Channel list with 24-hour red/yellow/green summary filters, expanded notification cards, per-channel and global snooze, configurable tap targets, and 8-character pairing code generation.
- **Mac (macOS 14+):** Menu bar panel with channel list and history, expanded notification cards, automatic local app matching by channel name on tap, launch-at-login toggle, and device pairing via 8-character code.
- **Apple Watch (watchOS 10+):** Automatic pairing from iPhone over WatchConnectivity, compact wrist notification cards, 24-hour status filters, and snooze controls.

## How it works

![Architecture diagram: Webhook to Cloudflare Worker and D1 to Apple APNs to iPhone, Mac, and Apple Watch](docs/images/architecture.svg)

Incoming requests hit `/h/:hook_token` on your Cloudflare Worker, which validates the token (`410 Gone` for deleted channels), enforces per-channel rate limits, returns `200 OK` immediately, and runs parsing plus direct HTTP/2 APNs delivery (`ES256` `.p8` JWT) inside `ctx.waitUntil()`. No third-party push relay is used.

## Privacy

- **No accounts:** Each device generates a local 64-character `device_secret` stored in Apple Keychain. Devices link through a single-use, 5-minute 8-character pairing code.
- **Zero content retention:** Notification text and webhook payloads are never written to D1. Request bodies are capped at 16 KB, push payloads stay within 4096 bytes, and Worker observability logging is disabled in [backend/wrangler.toml](backend/wrangler.toml).
- **Minimal server state:** D1 stores only device registrations, APNs tokens, channel names, hook tokens, snooze timestamps, and short-lived pairing codes.
- **Local history:** The 24-hour summary and notification history stay in the local App Group container on each device.
- **Safe links:** Only `https` image URLs and `http(s)` links are accepted from webhooks. Local app tap targets are chosen only on the device.

## Self-hosting quick start

Full setup instructions, including local LAN development and `dev:push`, are in [docs/SETUP.md](docs/SETUP.md) *(in Hungarian)*.

1. **Cloudflare D1:** In your own Cloudflare account, run `cd backend && npm install && npx wrangler d1 create noti`, put the printed `database_id` into [backend/wrangler.toml](backend/wrangler.toml), and apply migrations with `npm run migrate:remote`.
2. **Apple Developer:** In your own Apple Developer team, create the App Group, the App IDs for the apps and notification extensions, and an APNs `.p8` key (Key ID + Team ID).
3. **Bundle IDs:** Update `NOTI_TEAM_ID`, `NOTI_BUNDLE_ID`, and `NOTI_APP_GROUP` in [apple/Config.xcconfig](apple/Config.xcconfig) to match your team and identifiers.
4. **Deploy Worker:** Set `APNS_KEY_P8`, `APNS_KEY_ID`, `APNS_TEAM_ID`, and `PUBLIC_BASE_URL` via `npx wrangler secret put` in `backend/`, then run `npm run deploy`.
5. **Point apps at your Worker:** Copy [apple/Config.local.xcconfig.example](apple/Config.local.xcconfig.example) to `apple/Config.local.xcconfig` (git-ignored) and set `NOTI_API_BASE_URL` to your Worker URL (write `//` as `$(SLASH)$(SLASH)`).
6. **Build apps:** Run `cd apple && xcodegen generate`, open `Noti.xcodeproj`, and build `Noti-iOS`, `Noti-macOS`, or `Noti-watchOS`.

## Repository layout

```text
backend/        Cloudflare Worker (TypeScript, Hono), D1 migrations, webhook recognisers
apple/          XcodeGen project, Config.xcconfig, NotiCore Swift package, iOS/macOS/watchOS targets
assets/         Source SVG icon and mark
scripts/        AppIcon PNG generator (generate-icons.sh)
docs/           Contracts, Hungarian setup guide (SETUP.md), README images
SPEC.md         Product and brand specification (in Hungarian)
```

## Tests

```bash
# Backend (Vitest + TypeScript)
cd backend && npm test && npm run typecheck

# Shared Swift package
cd apple/Packages/NotiCore && swift test

# Apple UI tests (generate Xcode project first: cd apple && xcodegen generate)
xcodebuild -project apple/Noti.xcodeproj -scheme Noti-iOS -destination 'platform=iOS Simulator,name=iPhone 16' test
xcodebuild -project apple/Noti.xcodeproj -scheme Noti-macOS -destination 'platform=macOS' test
xcodebuild -project apple/Noti.xcodeproj -scheme Noti-watchOS -destination 'platform=watchOS Simulator,name=Apple Watch Series 10 (46mm)' test
```
