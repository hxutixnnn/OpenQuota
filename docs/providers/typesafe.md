# TypeSafe

Tracks your [TypeSafe](https://console.typesafe.ai) API connection and the number of models available
to your API key.

## What it tracks

| Metric | Meaning |
|---|---|
| Models | Count of models returned for your key |
| API Status | Whether the key successfully connected to the API |

Models stays visible on the provider card. API Status sits behind the provider's caret. Neither metric
is pinned to the menu bar by default.

## Why there is no dollar balance

TypeSafe does not expose a public billing or balance endpoint for API keys, so OpenQuota cannot measure
spend or remaining credit. The provider uses the models endpoint as a health check and links out to the
console for usage details.

## Where credentials come from

Create or copy a key at [console.typesafe.ai](https://console.typesafe.ai), then add it in
**Settings → API Keys** (recommended): expand TypeSafe, paste the key, and Save. The key is stored at
`~/.config/openquota/typesafe.json` and picked up on the next refresh.

You can also provide the key directly:

1. **Config file:** `~/.config/openquota/typesafe.json`:

   ```json
   { "apiKey": "..." }
   ```

   A plain-text file containing just the key, or `~/.config/typesafe/key.json`, also work.

2. **Environment variable:** set `TYPESAFE_API_KEY` in your shell profile. `JEV_API_KEY` is also accepted
   as a fallback. On launch the app reads your login shell's environment, so a key exported there is
   picked up even when the app starts from Finder or the Dock.

A key saved through the app overrides an environment key. Removing the saved key falls back to the
environment key, or to none.

## Under the hood

One REST call with a `Bearer` token:

- `GET https://api.typesafe.ai/v1/models` — the response schema is `ModelMetadataList`, with a `models`
  array of model objects. Entries with a non-empty `name` count toward the Models row.

## Troubleshooting

- **"No TypeSafe API key"** — add the key in Settings → API Keys, the config file, or
  `TYPESAFE_API_KEY`, then refresh.
- **"TypeSafe API key invalid"** — the API rejected the key with 401 or 403. Check or recreate it at
  console.typesafe.ai.
- **"Couldn't reach TypeSafe"** — the request did not complete. Check your connection.
- **"model data unavailable"** — the API returned a malformed response, or a non-auth HTTP error.
