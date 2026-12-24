# iPhone viewer

A read-only iOS app and WidgetKit extension in `Apps/iOS`. They show the same numbers as the Mac app by
reading the Mac's LAN endpoint (`GET /v1/limits`, Bearer token, port 6737; see the LAN contract). They
import `OpenQuotaCore` only for `LimitsSnapshot.decode(from:)`; no provider code or credentials run on the phone.

## Pair

1. On the Mac, turn on iPhone sharing and show the pairing QR code.
2. In the app, tap **Scan QR** (the scanner has a Close button). You can also paste the `openquota://pair?host=&port=&token=` link (a link opened from outside is validated before it replaces the current pairing), pick the
   Mac from the Bonjour list (you still type the token), or enter host, port and token by hand.
3. The app checks the pairing with a live request before saving it.

The pairing and the last good snapshot live in `UserDefaults(suiteName: "group.com.hxutixnnn.openquota")`,
so the app and widgets read the same data. The widget fetches live when WidgetKit asks for a timeline
(every ~15 minutes) and falls back to the cached snapshot, marked with a `wifi.slash` icon, when the Mac is
unreachable. The token is stored in plain App Group defaults and sent over plain HTTP on the local network.

## Dashboard

The phone draws the Mac's dashboard, not a second version of it: same provider order, same Always Visible
rows, same caret with the On Demand rows behind it, same meter bars and even-pace ticks, same wording
("62% left", "~86% left at reset", "Resets in 24d 14h"). The Mac resolves the pace verdict and the copy;
the phone renders it, so the two screens can't disagree about a number.

- The header shows how the data arrived: `Wi-Fi · Live`, `Tailscale · Live`, or `Offline · 12m ago` for the saved copy, plus how many providers are active or depleted.
- A quota at 0% left turns red with a flame, so it never looks blank.
- Tap a card's caret to open its On Demand rows (Usage Trend, spend history, balances) exactly as the Mac does. Opening and closing cards is a phone-only preference: doing it here does not move the Mac's popover, and the Mac's carets stay where they are.
- Tap a card or a row to jump straight to that provider's Customize detail. Press and hold anything for the Mac's right-click menu: hide a row or a whole provider, star a row for the menu bar, refresh the provider, or open Customize. The camera button turns a card into a picture (no tokens or account details) you can share or save.
- Swipe on a card header to scroll. To reorder providers on iPhone, open **Menu**, then **Customize**, and drag a provider. The new order syncs to your Mac.
- The refresh button on a home-screen widget fetches fresh data.
- Provider icons are generated from the Mac app's icons: run `script/ios_sync_icons.sh` after they change (the install script does it for you).

## Customize from either device

**Customize** on the phone edits the Mac's layout, and the Mac's Customize edits the phone's: one
arrangement, synced both ways. Turn a provider off on either side and it stops being fetched; drag to
reorder; in a provider's detail, drag a metric across the Always Visible / On Demand divider, switch a
metric on or off, and star up to two metrics per provider for the menu bar. A metric that is off stays
in both Customize lists, so either side can turn it back on, and it is never drawn on the dashboard.
Cards' open/closed state is the one exception: each device remembers its own.
The three display settings — Used/Left, countdown or exact reset time, and always-show-pacing — are the
same settings, so flipping one changes both screens.

Each edit is saved to the Mac immediately. If the Mac's layout changed since the phone last fetched it,
the write is refused rather than overwriting the newer arrangement: the phone pulls the current layout and
says so. A change made on the phone is one ⌘Z step away on the Mac.

Provider API keys, panel transparency, launch at login, updates and iCloud sync stay Mac-only.

## Away from home (Tailscale)

Add an optional Tailscale host so the app and widgets keep working off your Wi-Fi: the pairing link takes `&remote=<host>` (an IP like `100.x.y.z`, a `*.ts.net` name, `host:port`, or an `http(s)://` address), the manual form has a Remote / Tailscale Host field, and the app's menu has Remote Host to add, change or clear it later. The phone tries your Mac on the local network first (3 seconds), then the remote host. A rejected token is never retried elsewhere.

## Widgets

There are three Home Screen widgets, so Edit Widget only shows up where it is useful.

**OpenQuota (squared and lock screen)**
- Long-press, then Edit Widget: pick the **Provider** (empty follows the first one) and **Trackers**: 1, 2 or 3 (the default is 1).
- 1 tracker draws a ring with the percentage inside. A provider with only one tracker always draws the ring. With 2 or 3 trackers it draws bars instead, never rings: 2 trackers show title, percentage, bar and reset countdown; 3 trackers drop the countdown so they all fit. When a provider has more trackers than you ask for, the tightest ones are shown, in your dashboard's row order.
- A fully used quota turns red and reads "empty". The lock screen widgets are a circular gauge and a rectangular one with two gauges.

**OpenQuota Overview (rectangular)**
- It has no Edit Widget sheet. Set it up in the app: **Customize, then Rectangular Widget**. The screen has a live preview and saves straight to the widget.
- **Combine** shows up to four providers in a grid, in your Customize order, with a `4 of N` badge when more are on. By default it picks the first four with a percentage meter; the toggles let you choose, and the last selected provider cannot be turned off. A provider that only counts something (no percentage) shows its number, a dashed bar and what it counts.
- **Focus** shows one provider's bars in your dashboard's row order: how many trackers (1, 2, 3 or All) and whether to show reset countdowns. A provider with no rows shows "No data".
- Widgets placed with an earlier build as medium "OpenQuota" widgets are gone: add the Overview widget instead.

**OpenQuota All Quotas (large)**
- No Edit Widget sheet: it lists every quota the Mac reports for every enabled provider, in your Customize provider order, with each provider's quotas in your dashboard's row order.
- A provider's first line carries its icon and name; the rest of its quotas sit under it, one line each with the percent left and a bar. Counts (a balance, a reset allowance) show their number with a dashed bar.
- It fits 12 lines. When the Mac reports more, the footer counts the rest.
- It fetches fresh quotas when WidgetKit asks for a timeline (about every 15 minutes), when the app refreshes, and from the refresh button. When the Mac is unreachable it shows the saved snapshot in orange.

## Install on your iPhone

```sh
./script/ios_install.sh
```

Needs Xcode, XcodeGen (`brew install xcodegen`), a trusted, connected iPhone and the free Personal Team
`42ULQ3VDTK` signed in to Xcode. The script generates `OpenQuotaiOS.xcodeproj`, builds and signs with
`-allowProvisioningUpdates`, and installs with `devicectl`. Other flags:

- `--build-only` builds and signs without installing (no phone needed).
- `--simulator [name]` ad-hoc signs, installs and launches in a simulator.

Set `OPENQUOTA_IOS_DEVICE` or `OPENQUOTA_IOS_TEAM` to override the default device and team. Free Personal Team profiles expire after
7 days; rerun the script to re-sign. Apple also limits a free team to a few new App IDs per week.

## App Groups on a free team

App Groups work with a Personal Team: Xcode registers `group.com.hxutixnnn.openquota` and both embedded
provisioning profiles carry the `com.apple.security.application-groups` entitlement, so no fallback is needed.
In the simulator, builds must be ad-hoc signed (not `CODE_SIGNING_ALLOWED=NO`) or the group is not applied.
After every build the install script checks that the code in `SharedStore` and the entitlements use the same
group. A Debug build keeps its Swift code in `*.debug.dylib`, and a stale incremental copy can pair an old
group id in code with a new one in the entitlements; iOS then writes that suite into the app's private
container, the widget stays on "Open OpenQuota to pair", and the app looks healthy. The script fails instead;
delete `.build/ios` and rerun if it does.

## Test without a Mac server

```sh
python3 script/ios_stub_server.py --file stub-limits.json   # token: test-token, port 6737
```

Without `--file` it proxies the Mac app's loopback `127.0.0.1:6736/v1/limits`. The UI tests in
`Apps/iOS/UITests` take the dashboard and widget screenshots from the simulator once the group holds that pairing.
