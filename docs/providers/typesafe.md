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
session-authenticated API, so OpenQuota uses the same session your browser uses — automatically, in
most setups:

1. **Browser session (automatic).** Sign in to [console.typesafe.ai](https://console.typesafe.ai)
   in a Chromium browser on this Mac (Chrome, Arc, Brave, Edge, and similar). OpenQuota finds the
   session cookies in the browser's cookie store and decrypts them with the browser's *Safe
   Storage* key — the same pattern it uses for Claude Desktop. macOS asks for access to that
   Keychain item once; choose **Always Allow** and later refreshes are silent. TypeSafe needs
   nothing but the cookies, so the session is fully automatic. The cookies include the organization
   selection, so the balance tracks the organization active in that browser.

2. **Pasted capture (fallback).** For browsers OpenQuota can't read (Safari, Firefox) or headless
   setups: copy any `console.typesafe.ai/api/…` request as cURL from the Network tab and paste it
   under **Customize → TypeSafe → Console Session**. The paste must carry the `cookie` header — a
   paste of just the cookie header's value (`session=…; session_id=…`) also works. You can also
   drop the capture in `~/.config/openquota/typesafe.json` (`{ "apiKey": "curl …" }`) or export it
   as `TYPESAFE_CONSOLE_SESSION`.

The browser session wins when both exist, because it refreshes itself every time you sign in again
while a paste only goes stale. If you deny the Keychain prompt, OpenQuota falls back to a paste when
one is saved, and otherwise explains what it needs.

## When the session expires

Console sessions don't live forever. A browser's stored cookie can also outlive the server-side
session while still looking unexpired locally, so OpenQuota retries a saved paste when the browser
session is rejected before it reports an expired session. If both are stale, the card shows
**session expired** and the fix is the same capture again: copy a fresh request as cURL and paste
it. The error message says exactly that.

## Under the hood

One GET to the console API with the captured cookies:

- `GET https://console.typesafe.ai/api/billing/balance` — answers `{"balanceCents":499}` for the
  session's active organization; cents convert to the dollar figure the console displays.

An expired capture answers 401 (`session_expired`). The public inference API is not involved.
