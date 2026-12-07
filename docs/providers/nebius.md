# Nebius Token Factory

Tracks your [Nebius Token Factory](https://tokenfactory.nebius.com) API connection and the number of
models available to your API key.

## What it tracks

| Metric | Meaning |
|---|---|
| Models | Count of models returned for your key |
| API Status | Whether the key successfully connected to the API |

Models stays visible on the provider card. API Status sits behind the provider's caret. Neither metric
is pinned to the menu bar by default.

## Why there is no dollar balance

Nebius Token Factory does not expose a public billing or balance endpoint for API keys, so OpenQuota
cannot measure spend or remaining credit. The provider uses the models endpoint as a health check and
links out to the console for usage details.

## Where credentials come from

Create or copy a key at [tokenfactory.nebius.com/api-keys](https://tokenfactory.nebius.com/api-keys),
then add it in **Settings → API Keys** (recommended): expand Nebius Token Factory, paste the key, and
Save. The key is stored at `~/.config/openquota/nebius.json` and picked up on the next refresh.

You can also provide the key directly:

1. **Config file:** `~/.config/openquota/nebius.json`:

   ```json
   { "apiKey": "..." }
   ```

   A plain-text file containing just the key, or `~/.config/nebius/key.json`, also work.

2. **Environment variable:** set `NEBIUS_API_KEY` in your shell profile. On launch the app reads your
   login shell's environment, so a key exported there is picked up even when the app starts from Finder
   or the Dock.

A key saved through the app overrides an environment key. Removing the saved key falls back to the
environment key, or to none.

## Under the hood

One REST call with a `Bearer` token:

- `GET https://api.tokenfactory.nebius.com/v1/models` — the response schema is `ListModelResponse`,
  with a `data` array of model objects. Entries with a non-empty `id` count toward the Models row.

## Troubleshooting

- **"No Nebius Token Factory API key"** — add the key in Settings → API Keys, the config file, or
  `NEBIUS_API_KEY`, then refresh.
- **"Nebius Token Factory API key invalid"** — the API rejected the key with 401 or 403. Check or
  recreate it at tokenfactory.nebius.com.
- **"Couldn't reach Nebius Token Factory"** — the request did not complete. Check your connection.
- **"model data unavailable"** — the API returned a malformed response, or a non-auth HTTP error.
