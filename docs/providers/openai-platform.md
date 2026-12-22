# OpenAI Platform

Tracks organization spend on the [OpenAI Platform](https://platform.openai.com) from an
Organization Admin API key.

## What it tracks

| Metric | Meaning |
|---|---|
| This Month | Organization spend in the current UTC calendar month |
| Usage Trend | A day-by-day dollar sparkline with 31 daily points, including today |
| Today | Organization spend so far today (UTC) |
| This Week | Organization spend since Monday 00:00 UTC |

OpenQuota shows This Month and Usage Trend above the fold; Today and This Week sit behind the
provider's On Demand caret. Nothing is pinned to the menu bar by default.

These figures are the organization's own billing totals from OpenAI, not a local estimate, and cover
every API project and key in the organization. They can lag the OpenAI dashboard by a few minutes.

## Where credentials come from

Create an **Organization Admin** key at
[platform.openai.com/settings/organization/admin-keys](https://platform.openai.com/settings/organization/admin-keys),
then add it in **Settings → API Keys** (recommended): expand OpenAI Platform, paste the key, and Save.
The key is stored at `~/.config/openquota/openai.json` and picked up on the next refresh.

You can also provide the key directly (checked in this order, first match wins):

1. **Config file:** `~/.config/openquota/openai.json` — the file the Settings card writes:

   ```json
   { "apiKey": "sk-admin-..." }
   ```

   A plain-text file containing just the key also works.

2. **Environment variable:** set `OPENAI_ADMIN_KEY` in your shell profile (e.g. `~/.zshrc` or
   `~/.zprofile`). On launch the app reads your login shell's environment, so a key exported there is
   picked up even when the app is started from Finder or the Dock.

A key saved through the app overrides an environment key (the config file is checked first); removing
the saved key falls back to the environment key, or to none.

## Troubleshooting

- **"No OpenAI Admin API key"** — add the key in Settings → API Keys (or the config file / env var), then refresh.
- **"OpenAI rejected this Admin API key"** (HTTP 401) — the key is wrong or has been revoked. Create a fresh Admin key.
- **"This key can't read organization costs"** (HTTP 403) — a standard project key (`sk-...`) can't read
  organization billing. Use an Organization Admin key (`sk-admin-...`) with the `api.usage.read` scope.
- **"OpenAI is rate-limiting usage requests"** (HTTP 429) — wait a minute and refresh.
- **"OpenAI's usage service is having trouble"** (HTTP 5xx) — a temporary OpenAI-side failure; refresh later.

## Under the hood

One paginated REST call with a `Bearer` token:

`GET https://api.openai.com/v1/organization/costs?start_time=...&bucket_width=1d&limit=...`

The request starts at the earlier of the current UTC month start and 30 days before today, so one
pass covers This Month and the trend. Every USD `amount.value` inside a daily bucket is summed;
`amount.value` may be a JSON number or a decimal string. When `has_more` is true the client follows
`page=<next_page>` until the last page, with a page cap and a repeated-token guard.

Today, This Week, and This Month are UTC calendar windows. The week starts Monday at 00:00 UTC;
this provider intentionally follows OpenAI's UTC bucket boundaries rather than the Mac's local
calendar, so a bucket is never split or relabeled across a local midnight.
