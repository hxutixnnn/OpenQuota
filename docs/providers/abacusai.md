# Abacus.AI

Tracks your Abacus.AI monthly credits by asking the `abacusai` CLI that is already signed in on
this Mac.

## What it tracks

| Metric | Meaning |
|---|---|
| Monthly Credits | Percent of this calendar month's credit cap still available, with a countdown to the refill |

Monthly Credits shows the percent left so it reads like every other quota meter in OpenQuota. It is
always visible and pinned to the menu bar by default. It resets on the first of each calendar month.
When the CLI reports a plan label, OpenQuota shows it beside the provider name.

## Where credentials come from

Nothing to configure: the provider reuses the login your `abacusai` CLI already stores. OpenQuota
looks for the binary at `~/.abacusai/bin/abacusai`, `~/.local/bin/abacusai`,
`/opt/homebrew/bin/abacusai`, and `/usr/local/bin/abacusai`, in that order. Install the CLI and sign
in once, then enable Abacus.AI in **Customize**.

## Under the hood

OpenQuota runs `abacusai -p --input-format stream-json --output-format stream-json` and sends one
`get_usage` control request, the same usage object the CLI prints for `/usage`. No turn is started,
so no credits are spent. The answer carries the plan label and a list of meters; each meter with a
positive limit becomes a percent progress row (credits used against the cap), and `rate_limit_spend`
is labeled Monthly Credits.

The CLI sends no reset date for enterprise organizations. Because the meter is a calendar-month
allowance, OpenQuota counts down to local midnight on the first of the next month in that case. The
request is abandoned after 20 seconds.

## Troubleshooting

- **"abacusai CLI not found"** — install the Abacus.AI CLI, or add it to one of the paths above.
- **"abacusai CLI did not report usage before timing out"** — the CLI answered nothing in 20 seconds;
  run `abacusai` once in a terminal to check that the login still works.
- **"Abacus.AI reported no usage meter for this organization"** — the account answered with no meter
  carrying a limit, which usually means the organization has no credit plan to report.
