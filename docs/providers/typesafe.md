# TypeSafe

Tracks your [TypeSafe](https://console.typesafe.ai) credit balance — the prepaid dollar amount the
console shows under Settings → Billing.

## What it tracks

| Metric | Meaning |
|---|---|
| Balance | Your current credit balance in dollars, read from the console's billing API |

Balance stays visible on the provider card and is not pinned to the menu bar by default.

## Where credentials come from

TypeSafe does not expose a public billing or balance endpoint for API keys — the inference API
(`api.typesafe.ai`) only serves model inference. The balance lives behind the console's
session-authenticated API, so OpenQuota uses the same session your browser uses. You capture it once
and paste it:

1. Open [console.typesafe.ai](https://console.typesafe.ai) and sign in.
2. Open the browser's developer tools (⌥⌘I) and switch to the **Network** tab.
3. Reload the page so the console calls its API.
4. Find any request to `console.typesafe.ai/api/…` (for example `api/billing/balance`), right-click
   it, and choose **Copy → Copy as cURL**.
5. In OpenQuota, open **Customize → TypeSafe → Console Session**, paste, and Save. The capture is
   stored at `~/.config/openquota/typesafe.json` and picked up on the next refresh.

The paste must carry the `cookie` header — every console API request sends it. A paste of just the
cookie header's value (`session=…; session_id=…`) also works, because TypeSafe needs nothing else.
The cookies include the organization selection, so the balance tracks the organization that was
active when you copied the request. You can also provide the capture directly:

1. **Config file:** `~/.config/openquota/typesafe.json`:

   ```json
   { "apiKey": "curl 'https://console.typesafe.ai/api/billing/balance' -H 'cookie: …'" }
   ```

   The `apiKey` field holds the pasted capture verbatim; OpenQuota parses the cookie header out of
   it. A plain-text file containing just the capture, or `~/.config/typesafe/key.json`, also work.

2. **Environment variable:** set `TYPESAFE_CONSOLE_SESSION` in your shell profile.

A capture saved through the app overrides an environment capture. Removing the saved capture falls
back to the environment one, or to none.

## When the session expires

Console sessions don't live forever. When yours expires, the card shows **session expired** and the
fix is the same capture again: copy a fresh request as cURL and paste it. The error message says
exactly that.

## Under the hood

One GET to the console API with the captured cookies:

- `GET https://console.typesafe.ai/api/billing/balance` — answers `{"balanceCents":499}` for the
  session's active organization; cents convert to the dollar figure the console displays.

An expired capture answers 401 (`session_expired`). The public inference API is not involved.
