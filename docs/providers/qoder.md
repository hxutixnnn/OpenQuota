# Qoder

Tracks your Qoder plan's credit quota by asking the `qodercli` that is already signed in on this Mac.

## What it tracks

| Metric | Meaning |
|---|---|
| Plan Credits | Credits used this billing window against the plan's total allowance |
| Pack Credits | Credits used out of the personal resource packs (campaign grants and purchases) |

Plan Credits is pinned to the menu bar by default; both rows are enabled out of the box. The plan's
reset time is the `expiresAt` instant Qoder reports for the current quota window, so the row counts
down to when the allowance refills. The payload aggregates all resource packs into one bucket and
carries no per-pack expiry, so Pack Credits has no countdown. The two pools are independent: when the
plan allowance is drained (or a trial ends), Pack Credits still reports on its own. When Qoder reports
your plan (its `userType`), OpenQuota shows a readable form of it beside the provider name — for
example `personal_professional_trial` becomes "Personal Professional Trial".

## Where credentials come from

Nothing to configure: the provider reuses the login your `qodercli` already stores at
`~/.qoder/.auth/user`. OpenQuota looks for the binary at `~/.local/bin/qodercli`,
`~/.qoder/bin/qodercli`, `/opt/homebrew/bin/qodercli`, and `/usr/local/bin/qodercli`, in that order.
Sign in once with the CLI (or the Qoder app), then enable Qoder in **Customize**.

## Under the hood

OpenQuota runs `qodercli --sdk` with `QODER_AGENT_SDK_DAEMON=1` and speaks the CLI's NDJSON daemon
protocol. It sends one `daemon.initialize` request (protocol v2, `multi_session_v2`, `qodercli`
auth), then one `daemon.get_usage_info` request, and reads the same quota the CLI's `/usage` shows:
`userQuota` (`total`, `used`, `unit`, plus `expiresAt` for the reset) and `addOnQuota`, the aggregate
of the account's personal resource packs. No turn is started, so no credits are spent.

The direct HTTP quota endpoints sign each request with HMAC over a WASM module and encrypt the
response, so reusing the CLI's own authenticated transport avoids reimplementing that. The request
is abandoned after 20 seconds.

## Troubleshooting

- **"qodercli not found"** — install the Qoder CLI, or add it to one of the paths above.
- **"qodercli is not signed in"** — run `qoder` once in a terminal and authenticate; usage appears on
  the next refresh.
- **"qodercli did not report usage before timing out"** — the CLI answered nothing in 20 seconds; run
  `qoder` once in a terminal to check that the login still works.
- **"Qoder reported no credit quota for this account"** — the account has no credit-based plan to
  report, so there is nothing to meter.
