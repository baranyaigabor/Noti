# Noti: Phase 3 contract (device group, macOS, watchOS)

Extends `docs/CONTRACT.md`, which stays binding (tokens, store, brand, English only). Where this file
and SPEC section 7 differ, this file wins: it records what the user approved on 2026-12-28.

## Product rules

- A user's iPhone, Mac and Watch form one **device group**. No account. Every device keeps its own
  `device_secret`, which never leaves the device and is never shown to another one.
- Everything in a group is shared: channels created on any device, deletes, channel snoozes.
  Global snooze stays per device. Event history is local per device and is never sent anywhere.
- The iPhone shows an 8-character code, the Mac asks for it. No QR code. The Watch gets its code from the
  iPhone through WatchConnectivity, without user input.
- Any device of the group can unlink any other, which stops its notifications at once.
- A stranger must never get into a group, or learn that one exists.

## HTTP API additions (all need `X-Device-Secret`, errors as in Phase 1)

| Call | Success | Errors |
| :-- | :-- | :-- |
| `POST /v1/sync/pair-code` | 200 `{ "code": "K7PX-4M2Q", "expires_at": 1766950300 }` | 409 `device_not_registered` |
| `POST /v1/sync/claim` body `{ "code": "k7px4m2q" }` | 200 `{ "channels": [ ...as GET /v1/channels ] }` | 404 `invalid_or_expired_code`, 409 `device_not_registered`, 409 `group_full`, 400 `own_code`, 429 |
| `GET /v1/sync/devices` | 200 `{ "devices": [ { "id", "platform", "is_current", "linked_at" } ] }`, only itself when not grouped | |
| `DELETE /v1/sync/devices/:id` | 200 `{ "removed": true }` | 404 for unknown ids and for devices of other groups, 409 `not_linked` when the target is alone (its channels stay) |

- Code: 8 symbols of Crockford base32 (`0-9A-Z` without `I L O U`), CSPRNG, shown as `XXXX-XXXX`. Input is
  case-insensitive, ignores spaces and dashes, maps `O` to `0` and `I`/`L` to `1`. Valid 5 minutes, single
  use (consumed atomically), a new code replaces the device's previous one. Claims are rate limited more
  strictly than the rest of the API. Wrong, expired and used codes give the same answer.
- `id` is a random public id, never derived from the secret. `linked_at` is unix seconds.
- Claiming merges the caller's own ungrouped channels into the group. A caller that is already in another
  group leaves that one first, as if it had been unlinked. At most 10 devices per group.
- Unlinking removes the device's links to all channels of the group. The device itself then starts empty.
  A channel is deleted when no device is linked to it any more.
- `POST /v1/channels` links the new channel to every device of the group.
- Migrations are additive (`0002_*.sql`). Live data exists: channels, hook URLs and devices must survive.

### Push additions

- Every alert push carries `apns-collapse-id: <event_id>`, the same for all devices, so that iPhone and
  Watch do not both alert for one event (check Apple's current guidance).
- When a channel is created, deleted or snoozed, or a device joins or is unlinked, all **other** affected
  devices get a silent push: `apns-push-type: background`, `apns-priority: 5`,
  `{"aps":{"content-available":1},"noti_sync":1}`. Best effort: a failure never affects the API answer.
  Clients also sync when they become active, so a lost silent push only delays the update.
- `apns-topic` is the registered `bundle_id` of each device.

## Apple targets

| Target | Bundle id (from Config.xcconfig) | Notes |
| :-- | :-- | :-- |
| `Noti-iOS`, `NotificationService` | as before | iOS app embeds the Watch app |
| `Noti-macOS` | `$(NOTI_BUNDLE_ID).mac` | product `Noti`, macOS 14+, LSUIElement, sandbox, network client, hardened runtime |
| `NotificationService-macOS` | `$(NOTI_BUNDLE_ID).mac.NotificationService` | embedded in the Mac app |
| `Noti-watchOS` | `$(NOTI_BUNDLE_ID).watchkitapp` | product `Noti`, watchOS 10+, `WKCompanionAppBundleIdentifier`, `WKRunsIndependentlyOfCompanionApp` |
| `NotificationService-watchOS` | `$(NOTI_BUNDLE_ID).watchkitapp.NotificationService` | embedded in the Watch app |
| `NotiUITests`, `NotiMacUITests`, `NotiWatchUITests` | | |

Schemes: `Noti-iOS`, `Noti-macOS`, `Noti-watchOS`. macOS entitlement keys differ from iOS
(`com.apple.developer.aps-environment`). All apps and extensions of one platform share the App Group.

Source layout under `apple/Targets/`:

- `Shared/`: `AppModel` and everything platform neutral, compiled into all three apps (no UIKit or AppKit).
- `NotificationService/`: one implementation for all three extensions.
- `iOSApp/`, `MacApp/`, `WatchApp/`: each with `App/` (lifecycle) and `Views/` (design).

## Shared app API (additions to `AppModel`)

```swift
/// What differs per platform. Implemented in each target's App/ folder, injected into AppModel.
@MainActor protocol PlatformServices: AnyObject {
  func registerForRemoteNotifications()
  func open(_ url: URL)                       // browser; on watchOS: no-op or the system handoff
  func openNotificationSettings()
  func groupDidChange()                       // iOS: tells the Watch to refresh; others: no-op
}

struct PairCode: Sendable, Equatable { let code: String; let expiresAt: Date }     // in NotiCore
struct LinkedDevice: Identifiable, Sendable, Hashable {                            // in NotiCore
  let id: String; let platform: String; let isCurrent: Bool; let linkedAt: Date }

extension AppModel {
  private(set) var linkedDevices: [LinkedDevice]        // current device included, empty until loaded
  var isLinked: Bool                                     // more than one device in the group
  func loadLinkedDevices() async
  func requestPairCode() async throws -> PairCode        // throws AppModelError
  func claimPairCode(_ code: String) async throws        // then refreshes; throws AppModelError
  func unlinkDevice(_ id: String) async -> Bool          // unlinking the current device clears the local data
  func handleSilentPush() async                          // noti_sync: refresh from the server
  var highestUnreadLevel: AlertLevel?                    // red > yellow, last 24 h, unread only; nil for green
}
```

`NotiAPIClient` gains `requestPairCode()`, `claimPairCode(_:)`, `listDevices()`, `unlinkDevice(id:)`.
`AppModel.preview(empty:)` also fills `linkedDevices` and works for the new calls without network.

## Behaviour per platform

- **iOS**: "Connect device" sheet, reached from the list screen (identifier `list.devices`): code with
  countdown and renewal, list of linked devices, unlink with confirmation. `WCSession` answers the
  Watch's code request, also when the app is woken in the background for it.
- **macOS**: status item with the template logo and a red or yellow dot for `highestUnreadLevel`. Click toggles
  a borderless, square 360 x 480 pt panel below the item (no NSPopover chrome). Closes on Esc and on a click outside. Content per SPEC 7.2, footer: Connect iPhone or
  linked devices, Launch at login (`SMAppService.mainApp`), Quit. Clicking a notification opens its URL, else
  the channel. Snooze actions on the notification.
- **watchOS**: SPEC 7.3 without the optional complication. On first launch it asks the iPhone for a pair code and
  claims it with its own secret. It retries when the phone becomes reachable, and works on its own afterwards.

Accessibility identifiers: Phase 2 names are reused where the element is the same. New: `list.devices`,
`devices.code`, `devices.renew`, `devices.row.<platform>`, `devices.unlink.<platform>`, `devices.done`,
`mac.pair.code`, `mac.pair.submit`, `mac.footer.devices`, `mac.footer.login`, `mac.footer.quit`,
`watch.pair.status`, `watch.pair.retry`.

## Test environment

- **Do not touch any physical iPhone, iPad or Watch.** Simulators: create your own (`Noti...` names). Never use
  CardyPhone, Calendar Latest iPhone or the watch paired with it.
- Never call the production server from tests. Use a local backend and pass its URL as `NOTI_API_BASE_URL`.
