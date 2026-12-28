# Noti: rich notifications contract

Extends `CONTRACT.md` and `CONTRACT-PHASE3.md`. Approved by the user on 2026-12-28, look: `docs/design/rich-*.html`.
Goal: every incoming webhook becomes a readable notification with the right colour. Raw JSON is never shown.

## 1. Push payload (backend writes, NotiCore reads)

`aps.alert` gains `subtitle`. `aps.thread-id` is the hook token (one stack per channel). `aps.category` stays `NOTI_ALERT`.
`noti` keeps its fields and gains two optional ones. Old app versions ignore them.

- `noti.open_path`: starts with exactly one `/`. Joined to the channel's own web address when that is set (Seerr).
- `noti.card`:

| Key | Type | Used for |
| :-- | :-- | :-- |
| `template` | `metric status progress amount message error image media data text` | which focal point; unknown = `data` |
| `source` | string | header, for example `NodeStats` |
| `badge` | string, upper case, max 14 | `CRITICAL`, `RESOLVED`, `PENDING`; colour comes from `noti.level` |
| `title` | string | small line above the focal value, or the title of a media card |
| `value` | string | the big focal text: `96.4%`, `DOWN`, `€49.00` |
| `label` | string | what `value` is: `CPU USAGE` |
| `detail` | string | `Movie · 2024` |
| `text` | string | message, synopsis, plain text |
| `from` | string | sender of a message |
| `bar` | `{value,min,max,limit?,unit?}` numbers, unit string | bar with a tick at `limit` |
| `steps` | max 50, `{total,current,state:"failed"\|"running"\|"done",label?}` | segments, 1-based `current` |
| `code` | `{lines:[{n?,t}],mark?,note?}` | max 5 lines, `mark` = line number of the failing one |
| `image` | https URL | poster (`media`) or picture (`image`) |
| `fields` | `[{k,v,at?}]`, max 6 | upper case short labels, readable values. `at` (unix seconds): the device shows this moment in its own time zone instead of `v` |
| `open` | string, max 24 | button text: `Open run`; default `Open` |

Every key except `template` is optional and is left out when the sender did not give the data. Nothing is invented.
The whole push stays within 4096 bytes. Shrink order: card.code, card.text, card.fields from the end, card.image, then url,
body, title as today. A card that lost its focal content becomes `data` or `text`.

`apns-collapse-id`: for an event with an incident key (same alert rule, monitor, request, workflow), a stable id of at most
64 bytes derived by SHA-256 from hook token + key, so "recovered" replaces "triggered". Otherwise the event id, as today. The same
value for all devices. `event_id` stays unique per event, so the local history keeps both.

## 2. Texts (English, short, sentence case)

- title: what happened, with the number and the place: `CPU 96% on home-server`
- subtitle: `<source or channel> · <state>`: `NodeStats · Critical`
- body: the most useful detail: `Above 90% for 5 min`. Never a repeat of the title, never ids, never JSON.

Levels: red = failed, down, critical, error, declined. yellow = waiting, warning, degraded. green = ok, info, resolved, paid.

## 3. Opening on tap (client only)

The target app is chosen on the device by the user, never by a webhook, so a leaked hook URL cannot start apps.

1. the message's own link, when it points to something specific (its path is not empty or `/`, or it has a query)
2. the channel's web address + `open_path`, when both exist
3. the channel's target: an app (Mac: bundle id; iPhone: a link such as `nodestats://` or `https://…`)
4. the message's link to a front page
5. the channel in Noti. Also when opening fails.

`ChannelTarget` is stored per device, in the local store, and survives `sync(remote:)`. On the Mac, when nothing is set,
an installed app whose name equals the channel name (case-insensitive) is used automatically and shown as such.
Only http(s) links are ever taken from a webhook. For the target, `javascript`, `data`, `file` and Noti's own schemes are refused.

## 4. Ownership in this round

| Slice | Paths |
| :-- | :-- |
| BACKEND | `backend/**`, the webhook part of `README.md` |
| CORE + APPS | `apple/**` except the CARD paths |
| CARD (design) | `apple/Packages/NotiCore/Sources/NotiCore/Theme/Card/**` |

`NotiCard` (NotiCore/Models/NotiCard.swift) is fixed: ask before changing it.
