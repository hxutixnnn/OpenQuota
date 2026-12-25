# Nebius Token Factory

Tracks your [Nebius Token Factory](https://tokenfactory.nebius.com) account balance — the prepaid
dollar credit the console shows in its header.

## What it tracks

| Metric | Meaning |
|---|---|
| Balance | Your current account balance in dollars, read from the console's billing gateway |

Balance stays visible on the provider card and is not pinned to the menu bar by default.

## Where credentials come from

Nebius Token Factory does not expose a public billing or balance endpoint for API keys. The balance
lives behind the console's session-authenticated billing gateway, so OpenQuota uses the same session
your browser uses — automatically, in most setups:

1. **Browser session (automatic).** Sign in to
   [tokenfactory.nebius.com](https://tokenfactory.nebius.com) in a Chromium browser on this Mac
   (Chrome, Arc, Brave, Edge, and similar). OpenQuota finds the session cookies in the browser's
   cookie store and decrypts them with the browser's *Safe Storage* key — the same pattern it uses
   for Claude Desktop. macOS asks for access to that Keychain item once; choose **Always Allow** and
   later refreshes are silent. The CSRF token and tenant id the billing gateway demands are derived
   automatically: the CSRF token comes from the console bootstrap page (or the session's own
   double-submit cookie), and the tenant id is scanned out of the signed session payload itself.
   Nothing is pasted and nothing leaves your Mac.

2. **Pasted capture (fallback).** For browsers OpenQuota can't read (Safari, Firefox) or headless
   setups, the manual capture still works: open the browser's developer tools, copy any
   `tokenfactory.nebius.com/api-mfe/billing/…` request as cURL from the Network tab, and paste it
   under **Customize → Nebius Token Factory → Console Session**. The paste must carry the `cookie`,
   `x-csrf-token`, and `x-tenant-id` headers — every billing request sends all three. You can also
   drop the capture in `~/.config/openquota/nebius.json` (`{ "apiKey": "curl …" }`) or export it as
   `NEBIUS_CONSOLE_SESSION`.

The browser session wins when both exist, because it refreshes itself every time you sign in again
while a paste only goes stale. If you deny the Keychain prompt, OpenQuota falls back to a paste when
one is saved, and otherwise explains what it needs. A paste saved through the app overrides an
environment capture.

## When the session expires

Console sessions don't live forever. A browser's stored cookie can also outlive the server-side
session while still looking unexpired locally, so OpenQuota retries a saved paste when the browser
session is rejected before it reports an expired session. If both are stale, the card says so;
signing back in in your browser fixes the automatic path on the next refresh, and a fresh paste
fixes the manual one.

When the payments page renews a browser session, OpenQuota uses the replacement
cookies for billing and keeps them in memory after a successful read. A change
to the browser login discards that renewal. OpenQuota never writes to the browser.
If the server has already expired the session, reopen the payments page in the
signed-in browser. The previous balance stays marked outdated until billing succeeds.
