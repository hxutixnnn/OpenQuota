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
your browser uses. You capture it once and paste it — the same workflow other Nebius tooling
(TokenPulse, for example) uses:

1. Open [tokenfactory.nebius.com](https://tokenfactory.nebius.com) and sign in.
2. Open the browser's developer tools (⌥⌘I) and switch to the **Network** tab.
3. Open the payments page (**Organization → Payments**) so the console calls its billing API.
4. Find any request to `tokenfactory.nebius.com/api-mfe/billing/…`, right-click it, and choose
   **Copy → Copy as cURL**.
5. In OpenQuota, open **Customize → Nebius Token Factory → Console Session**, paste, and Save. The
   capture is stored at `~/.config/openquota/nebius.json` and picked up on the next refresh.

The paste must carry the `cookie`, `x-csrf-token`, and `x-tenant-id` headers — every billing request
sends all three, so any of them works. You can also provide the capture directly:

1. **Config file:** `~/.config/openquota/nebius.json`:

   ```json
   { "apiKey": "curl 'https://tokenfactory.nebius.com/api-mfe/billing/…' -H 'cookie: …' -H 'x-csrf-token: …' -H 'x-tenant-id: …'" }
   ```

   The `apiKey` field holds the pasted capture verbatim; OpenQuota parses the headers out of it.
   A plain-text file containing just the capture, or `~/.config/nebius/key.json`, also work.

2. **Environment variable:** set `NEBIUS_CONSOLE_SESSION` in your shell profile.

A capture saved through the app overrides an environment capture. Removing the saved capture falls
back to the environment one, or to none.

## When the session expires

Console sessions don't live forever. When yours expires or rotates, the card shows **session
expired** and the fix is the same capture again: copy a fresh billing request as cURL and paste it.
The error message says exactly that.

## Under the hood

Two POSTs to the console billing gateway, with the captured cookie, CSRF token, and tenant id:

- `POST /api-mfe/billing/gateway/root/customers/getBillingEntitiesCreationStatus` with the tenant id —
  resolves the account's customer and contract ids.
- `POST /api-mfe/billing/gateway/root/customers/getBalance` with the contract id — answers the
  balance as a decimal string ("24.99") in the contract's currency (Nebius bills in USD).

Success responses come back as HTTP 201, and an expired capture answers 401/403. The public
inference API (`api.tokenfactory.nebius.com/v1`) is not involved.
