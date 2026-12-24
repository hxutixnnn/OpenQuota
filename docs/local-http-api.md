# Local HTTP API

OpenQuota exposes a read-only HTTP API on the loopback interface so other local apps can consume the same usage data shown in the menu bar.

**Base URL:** `http://127.0.0.1:6736`

The server starts automatically with the app. If the port is already in use, the feature is silently disabled for that session.

## Routes

### `GET /v1/limits`

Returns a machine-facing envelope for all **enabled** providers. Providers and resources are keyed by
stable IDs; values are raw scalars with explicit units. This is the preferred route for new integrations
and the exact format printed by the `openquota` CLI.

### `GET /v1/limits/:id`

Returns the same envelope containing every provider the ID names. It works for disabled providers too.
Matching is plain string comparison: an exact provider ID names that provider, and a family ID
(`claude`, `codex`, `copilot`) names every account card of that family — with one account that's exactly the one
card. There is no aliasing or "pick the right account" logic; the same request always names the same
providers.

- **200 OK** — limits envelope with every matched provider that has data (an `errors` entry appears
  when a refresh failed; a matched provider with no data yet simply has no entry).
- **404 Not Found** — the ID names no known provider and no family.

### `GET /v1/usage`

Returns the legacy UI-oriented snapshots for all **enabled** providers, in your dashboard order. Existing
consumers remain supported while this route is deprecated; new consumers should use `/v1/limits`.

Both routes read the same rendered provider snapshots. When iCloud Sync is on, that means they both see
the same iCloud-combined usage as the dashboard; `/v1/usage` returns the old UI-oriented shape, while
`/v1/limits` projects the data into stable resource IDs and raw scalar values.

- **200 OK** — JSON array (may be empty `[]` if nothing has been fetched yet).

### `GET /v1/usage/:id`

Returns the latest snapshots for every provider the ID names (same matching as `/v1/limits/:id`).
Works for disabled providers too.

- **200 OK** — JSON array, one snapshot per matched provider that has one (`[]` when none do yet).
- **404 Not Found** — the ID names no known provider and no family.

> **Breaking change:** this route previously returned a single JSON object and `204` when the
> provider had no snapshot. It now always returns an array, so the shape stays identical whether an
> ID names one provider or a whole account family.

### Everything else

Methods other than `GET`/`OPTIONS` return **405**; unknown routes return **404**. When the server is already handling its maximum of 16 concurrent connections, requests get **503** — back off and retry.

## Limits response shape

```jsonc
{
  "schema": "openusage.limits.v1",
  "generatedAt": "2026-07-13T01:40:00.000Z",
  "providers": {
    "codex": {
      "displayName": "Codex",
      "plan": "Pro 200",
      "fetchedAt": "2026-07-13T01:39:30.000Z",
      "expiresAt": "2026-07-13T01:44:30.000Z",
      "stale": false,
      "resources": {
        "session": {
          "kind": "consumption",
          "unit": "percent",
          "used": 42,
          "limit": 100,
          "remaining": 58,
          "utilization": 0.42,
          "resetsAt": "2026-07-13T06:00:00.000Z",
          "windowSeconds": 18000
        },
        "credits": {
          "kind": "balance",
          "unit": "credits",
          "available": 821
        }
      }
    }
  },
  "errors": []
}
```

`kind` is `consumption` (`used`) or `balance` (`available`). Bounded consumption also carries `limit`,
`remaining`, and a 0–1 `utilization`. Reset, window, expiry-list, and `estimated` fields appear only when
the provider supplies that meaning. A provider or resource with no current value is omitted rather than
invented as zero. `expiresAt` is always `fetchedAt` plus the same five-minute freshness interval used by
the app and CLI; `stale` says whether that instant has passed. Refresh failures appear in `errors` as
`{"providerId":"…","message":"…"}` while a last-good provider snapshot remains available.
For bounded progress resources, `unit` follows the provider's live metric format. For example, Cursor
`totalUsage` is `percent` on percentage-based plans, `requests` on request-based Enterprise plans, and
`usd` when Cursor reports a dollar pool. Copilot `premiumCredits` is `percent` on paid plans and a
`credits` count on org-managed seats that only report personal `credits_used`. OpenCode `session`,
`weekly`, and `monthly` are `percent`. An untouched OpenCode `session` omits `resetsAt`; the field appears
with the anchored reset instant after the first model call starts the rolling window, even while `used`
is still 0 because OpenCode reports whole percentages. Mistral `apiAllowance` and `vibeStudioAllowance`
are `percent` meters over its monthly EUR allowances, with `windowSeconds` the exact calendar month
ending at `resetsAt`.

### Layout section

`/v1/limits` also carries an optional top-level `layout` object — the dashboard as it is drawn, so a
paired phone can mirror it instead of rebuilding it. It is omitted by the CLI and by older builds.

```jsonc
"layout": {
  "revision": 12,
  "settings": { "meterStyle": "remaining", "resetDisplay": "relative", "alwaysShowPacing": false },
  "providers": [
    {
      "id": "mistral", "displayName": "Mistral", "enabled": true, "expanded": false,
      "rows": [
        {
          "id": "mistral.apiAllowance", "title": "API Allowance",
          "resourceKeys": ["apiAllowance"],
          "placement": "always", "pinned": false, "enabled": true, "kind": "meter",
          "fill": 0.38, "severity": "critical", "tick": 0.72,
          "headline": "62% left", "warning": "Limit in 9d 22h", "warningFlame": true,
          "trailing": "Resets in 24d 21h"
        }
      ]
    }
  ]
}
```

`providers` is every provider the install knows, in dashboard order — enabling, disabling and
reordering happens through it. `expanded` is the Mac's own card state: a phone keeps its own carets and
never writes this field, so opening a card on either device leaves the other alone. `placement` is `always` (above the card's caret) or `onDemand` (behind
it). `enabled` is whether the metric is on the dashboard; a metric turned off still appears in `rows`
(so a Customize screen can list it and turn it back on) and is absent from the dashboard. A build that
predates the field never publishes hidden rows, so a missing `enabled` means shown. `kind` is `meter`,
`text` or `chart`; charts carry `points` and an optional `note`. The strings are
finished display copy — `headline`, `warning`, `trailing`, `subtitle` — resolved by the Mac with the
user's Used/Left, countdown/exact and always-show-pacing settings, so a client renders text rather than
re-deriving pace. `fill` and `tick` are 0–1 fractions on the bar, already framed by the same settings.
`resourceKeys` names the resource keys from the table above that a row draws, so a client built on the
resource table (the widgets) can put those rows in dashboard order. A metric that exports no limits
omits it, as does a build that predates the field.
`revision` changes on every layout edit.

### Public resources

| Provider | Resource keys |
| --- | --- |
| Claude | `session`, `weekly`, `sonnet`, `fable`, `extraUsage`, `rateLimitResets` |
| Codex | `session`, `weekly`, `spark`, `sparkWeekly`, `credits`, `creditValue`, `rateLimitResets` |
| Cursor | `totalUsage`, `grokBot`, `autoUsage`, `apiUsage`, `onDemand`, `requests`, `credits` |
| Antigravity | `geminiSession`, `geminiWeekly`, `nonGeminiSession`, `nonGeminiWeekly` |
| Copilot | `premiumCredits`, `extraUsage`, `orgCredits`, `orgSpend`, `chat`, `completions` |
| Devin | `daily`, `weekly`, `extraUsageBalance` |
| Grok | `weekly` |
| Mistral | `apiAllowance`, `vibeStudioAllowance` |
| Ollama | `session`, `weekly`, `monthly` |
| OpenCode | `session`, `weekly`, `monthly` |
| OpenRouter | `credits`, `balance`, `keyLimit` |
| Z.ai | `session`, `weekly`, `webSearches` |

Charts, colors, subtitles, formatted badges and historical spend periods stay out of the resource
table; the `layout` section below carries the dashboard's rows and the copy they already render. Codex's combined Credits UI row becomes two scalar resources: `credits` and `creditValue`. A metric the app does not show is never a resource: Antigravity's separate "Gemini 4 Argon" weekly quota has no meter, so it has no key.

## Legacy usage response shape

```jsonc
{
  "providerId": "claude",
  "displayName": "Claude",
  "plan": "Team 5x",
  "lines": [
    {
      "type": "progress",
      "label": "Session",
      "used": 42.0,
      "limit": 100.0,
      "format": { "kind": "percent" },          // or "dollars", or "count" (+ "suffix")
      "resetsAt": "2026-03-26T13:00:00.161Z",   // optional
      "periodDurationMs": 18000000,             // optional
      "color": null
    },
    {
      "type": "text",
      "label": "Today",
      "value": "$5.17 · 9.2M tokens",
      "color": null,
      "subtitle": null
    },
    {
      "type": "badge",
      "label": "Pay as you go",
      "text": "2500 cap",
      "color": "#22c55e",
      "subtitle": null
    },
    {
      "type": "barChart",
      "label": "Usage Trend",
      "points": [
        { "label": "Mar 25", "value": 1200000.0, "valueLabel": "1.2M tokens" },
        { "label": "Mar 26", "value": 2400000.0, "valueLabel": "2.4M tokens" }
      ],
      "note": "Estimated from local Claude logs at API rates.",
      "color": null
    }
  ],
  "fetchedAt": "2026-03-26T11:16:29.000Z"
}
```

Line types are `progress`, `text`, `badge`, and `barChart`. A `barChart` line carries a `points` array — one `{ label, value, valueLabel? }` per day, oldest first — plus an optional `note`; `value` is the day's token count, `valueLabel` its pre-formatted readout, and `label` a localized month/day (e.g. "Mar 25"). `fetchedAt` is when the snapshot was last fetched successfully (ISO 8601).

The in-app model breakdown shown when hovering spend rows is not included in this API yet. Spend rows continue to serialize as the same `text` lines so existing local integrations keep their current shape.

## Errors

```json
{ "error": "provider_not_found" }
```

Codes: `provider_not_found`, `not_found`, `method_not_allowed`, `server_busy`, `encoding_failed`.
The limits routes return **500** with `encoding_failed` if the snapshot cannot be serialized.

## CORS and privacy

All responses include permissive CORS headers (`Access-Control-Allow-Origin: *`, methods `GET, OPTIONS`). `OPTIONS` requests return **204** for preflight.

The server only listens on the loopback interface (`127.0.0.1`), so it is not reachable from other machines on your network. Because the CORS header is permissive, though, a web page open in your browser can read your usage snapshots from this API while the app is running. The data exposed is the same usage numbers shown in the menu bar — no credentials or tokens are ever served. This matches the original app's behavior so existing integrations keep working.

## Optional iPhone sharing

**Share With iPhone** starts a separate listener on port **6737** and advertises it through Bonjour
as `_openquota._tcp` with `v=1`. It serves `GET /v1/limits` — the same JSON as the loopback endpoint,
including `layout` — and accepts one write: `PUT /v1/layout`. Both require
`Authorization: Bearer <pairing token>`; missing or incorrect tokens return **401**, and other routes
with a valid token return **404**. The loopback server on port 6736 stays read-only.

`PUT /v1/layout` takes the whole `layout` object back, with the edits applied. It is guarded by
`revision`: a body whose `revision` does not match the live layout is refused with **409**
`{"error":"stale_revision"}`, so a phone holding an overnight snapshot cannot overwrite newer Mac edits.
A malformed body returns **400**; a third menu-bar pin or an unknown metric returns **422**. A write
carries each row's `enabled`, so a phone can switch a metric on or off on the Mac's dashboard. A
successful write answers **200** with the layout as it now stands, and registers an undo step on the Mac,
so ⌘Z still works after a change made from the phone.
When the Mac has an active Tailscale IPv4 address, the pairing QR code and link include it as an
optional fallback. The listener accepts IPv4 and IPv6, including connections to the Mac’s Tailscale
address. All addresses use port 6737 and the same token. The service uses HTTP, so only
turn it on on a trusted network.

## Caching behavior

The API serves whatever the app is showing: only successful fetches replace data, so a failed refresh never blanks the API — you keep getting the last good snapshot. See [Refreshing & caching](refreshing.md).
