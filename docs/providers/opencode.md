# OpenCode

Tracks your OpenCode-hosted usage — the **Go** subscription and the **Zen** pay-as-you-go gateway. Go
plan windows come from OpenCode's official usage API. Spend tiles and the usage trend still come from
OpenCode's logs already on your Mac.

## What it tracks

| Metric | Meaning |
|---|---|
| Session | Go usage in the rolling 5-hour window, as a percent, with the reset countdown |
| Weekly | Go usage this week, as a percent (resets Monday UTC) |
| Monthly | Go usage this billing cycle, as a percent |
| DeepSeek Peak | Whether DeepSeek models are in a peak window right now (Go only): at peak they count 2× toward your Go allowance, off-peak 1×, with a countdown to the next flip |
| Today / Yesterday / Last 30 Days | Local cost and tokens across all your OpenCode-hosted usage (Go + Zen) |
| Usage Trend | A day-by-day sparkline of tokens over the last month |

When you have the Go subscription, OpenQuota shows "Go" beside the provider name.

The Session / Weekly / Monthly meters are **account-wide** — the same percents the OpenCode dashboard
shows, including usage from other machines. If you only use the Zen pay-as-you-go gateway (no Go
subscription), the cap meters are hidden and you'll just see the spend tiles.

## Where credentials come from

Use OpenCode as usual. OpenQuota reads the `opencode-go` API key from OpenCode's local data directory
(`~/.local/share/opencode`, or `$OPENCODE_DATA_DIR` / `$XDG_DATA_HOME` if you've set them) and sends it
as a Bearer token to the usage API. OpenCode 2 keeps that key in its local databases; OpenCode 1 keeps
it in `auth.json`. Once OpenCode 2 has moved your logins into its databases, OpenQuota ignores that
file. OpenCode 1 keeps using `auth.json`, even though recent 1.x versions already create the empty
database table. Logging out of Go in OpenCode 2 is respected. There's no login prompt and no token
to paste. Spend tiles still read the local SQLite logs in that same directory.

When OpenCode uses its built-in ChatGPT Pro/Plus OAuth login, that usage belongs to the Codex
subscription and appears in OpenQuota's **Codex** spend tiles and trend, including OpenCode 2's
local logs. It is not mixed into the OpenCode-hosted Go + Zen totals. Its separate per-request token
buckets are estimated with the same cache, long-context, and fast/priority rules as native Codex
usage. Each release channel (stable `opencode.db`, preview `opencode-next.db`) is judged by its own
login, so one channel on an API key never hides another channel's ChatGPT usage. Ordinary OpenAI
API-key traffic is not attributed to Codex.

## The meters and spend tiles

Go meters are percents from `GET https://opencode.ai/zen/go/v1/usage` — OpenCode's own accounting, not
an estimate. Each spend tile shows cost and tokens together (`$4.08 · 1.2M tokens`), the same as Claude /
Codex / Cursor. Those dollars come straight from the per-message cost OpenCode records for its hosted
gateways on this Mac, so they can be lower than account-wide Go usage. A period with no recorded local
usage reads "No data" rather than a misleading `$0.00`. No log data leaves your Mac.

While the rolling 5-hour session window has no usage in it, the Session row shows **Not started** on
the trailing label; hover explains that the session begins after your first message. Once the window is
running the row shows the countdown to its reset — including when OpenCode's whole-percent numbers
still read 0% because less than 1% has been used.

## DeepSeek peak hours

DeepSeek's prices double during peak hours, and OpenCode Go passes that through to your allowance:
during peak, DeepSeek V4.1 Flash and V4 Pro requests count **2×** toward your Go session, weekly,
and monthly caps; off-peak they count 1×. Peak runs **01:00-04:00 and 06:00-10:00 UTC, Monday
through Friday**. Weekends are always off-peak. The **DeepSeek Peak** row shows the current state
and counts down to the next flip. It only appears when your Go meters load — it describes Go
allowance burn, not Zen pay-as-you-go billing.

One gap: DeepSeek excludes Chinese public holidays from peak (the whole day bills off-peak), but
the app follows the plain Monday-Friday UTC clock and carries no holiday calendar. On a Chinese
public holiday that falls on a weekday, the row can read **Peak** while DeepSeek actually bills
off-peak.

## Troubleshooting

- **No Session / Weekly / Monthly meters** — those are Go-plan windows. You'll see them when you're
  logged into OpenCode Go and the key has an active subscription.
  Zen-only users see the spend tiles instead.
- **"OpenCode Go key was rejected"** — the local key was not accepted. Log into OpenCode Go again. If
  you have local usage, the spend tiles still show; only the Go meters are hidden. The same applies
  when the usage API can't be reached.
- **"No OpenCode Go subscription on this key"** — the key is valid but this account isn't on Go. The
  spend tiles still work if you use Zen locally.
- **"Couldn't read OpenCode's auth.json"** — the file exists but is unreadable or not valid JSON. Check
  its permissions, or log into OpenCode Go again to rewrite it.
- **Spend tiles show "No data"** — OpenQuota needs OpenCode's local database at
  `~/.local/share/opencode/opencode*.db`. Run an OpenCode session, then refresh.
- **"Couldn't read OpenCode's local database"** — the database (or data directory) exists but couldn't be
  read this refresh. If you're on Go, the percent meters still refresh; quit OpenCode and refresh to
  restore the tiles. If it persists, check the permissions on `~/.local/share/opencode`.

## Under the hood

Go windows: `GET https://opencode.ai/zen/go/v1/usage` with the `opencode-go` key as `Authorization:
Bearer …`. The response is `{ usage: { rolling, weekly, monthly } }`, each with `percent` and
`resetsAt`. A 401 is a rejected key; a 403 `EntitlementError` means no Go subscription.

Spend tiles and trend: assistant-message `cost` and token fields from every `opencode*.db` in the data
directory (OpenCode partitions its database by release channel — stable is `opencode.db`, the preview
line is `opencode-next.db` — so all channels are unioned). Both `opencode-go` (Go) and `opencode` (Zen)
count. OpenCode 1 logs to the `message` table and OpenCode 2 to `session_message`; both are read, and
completed context compactions count too. OpenCode 2 copies old messages into the new table under the
same ID, so each message is counted once. Read-only.
