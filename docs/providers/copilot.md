# Copilot

Tracks your GitHub Copilot quota using a GitHub token that Copilot tooling already left on your machine. No login flow, no browser cookies.

Each GitHub account you are signed in to gets its own Copilot card (for example a personal account and a work account), with separate limits. With a single account you keep the plain **Copilot** card.

## What it tracks

| Metric | Meaning |
|---|---|
| Credits | Share of your monthly AI-credit allotment used (the headline meter). On org-managed seats with no allotment, a plain count of your own credits used this cycle |
| Extra Usage | Premium interactions used beyond your included credits, once extra spend is enabled |
| Org Credits | AI credits your whole organization used this month (org-managed Business/Enterprise seats) |
| Org Spend | Dollars your organization was billed for AI credits beyond the included pool |
| Chat | Chat-message quota used |
| Completions | Code-completion quota used |

Credits and Extra Usage are Always Visible by default; Org Credits, Org Spend, Chat, and Completions start in On Demand behind the card's caret. Percent meters show percent used and, when the response includes one, a countdown to the next reset. The plan name (Pro, Business, Free, …) shows next to the provider.

Since June 2026 GitHub Copilot bills all plans by **AI credits**, so what each account shows differs by plan:

- **Paid plans** meter the credit pool — so you see Credits (and Extra Usage if you've turned on additional spend). Chat and completions are unlimited on paid plans, so those rows read "No data".
- **Free plans** have no credits, so Credits reads "No data"; instead you see your fixed Chat and Completions counts when you expand the card.
- **Org-managed seats (Copilot Business / Enterprise assigned by an organization)** return no per-seat percent quota. If the response's `premium_interactions` bucket carries a real `credits_used` count, OpenQuota shows it as **Credits** — a plain count, not a percentage, since this bucket's `entitlement` is 0 (no allotment to divide by). This is your *own* consumption and needs no special access. OpenQuota also looks the usage up in the organization's billing: it lists your organizations, finds the one whose billing reports Copilot AI-credit usage, and shows **Org Credits** (credits the whole org used this month) and **Org Spend** (dollars billed beyond the included pool). Two caveats there:
  - The Org Credits/Org Spend numbers are **organization-wide**, not your personal share — GitHub doesn't expose per-seat usage through that API.
  - Reading an org's billing requires you to be an **org owner or billing manager**. Regular members don't get Org Credits/Org Spend, but still see their own Credits count when the response carries one; if it doesn't, the meters read "No data".
- Org Credits is shown as a plain count, not a percentage: the billing API reports usage only, never the org's credit allotment, and OpenQuota doesn't fabricate a denominator.

## Alerts when the pool is used up

The **Spend Started** notification (in Settings → Notifications, default off) fires when Org Spend or Extra Usage crosses from zero to positive — the moment the included pool or credit allowance is used up and further usage bills as overage. It fires once per billing month and re-arms when the month-to-date total returns to zero. One caveat: it only works when overage billing is enabled for the account or org. If the org blocks spending beyond the pool, usage simply stops at exhaustion with no billing signal in the API, so there is nothing OpenQuota can observe to alert on.

A dollar credit figure (e.g. "$12 of $15 used") isn't shown: GitHub only exposes that through its logged-in web billing page, which would require reading browser cookies — OpenQuota does not do that. Editors like VS Code show the same credit *percentage* from this endpoint, not a dollar amount.

## Where credentials come from

Checked in this order (prompt-free files first, Keychain last):

1. Copilot editor token: `~/.config/github-copilot/apps.json` (older `hosts.json`) — written by the VS Code / JetBrains / Neovim Copilot plugins.
2. GitHub CLI config: `~/.config/gh/hosts.yml` (`oauth_token`, per account), when `gh` stores its token in a file.
3. GitHub CLI Keychain item (service `gh:github.com`, account = login), when `gh` stores its token in the system keyring.

### Several accounts

OpenQuota reads every account it can find, not just the first: each `users:` entry in `~/.config/gh/hosts.yml`, whose token is either written inline or kept in the Keychain (service `gh:<host>`, account = the GitHub login), plus the accounts in the Copilot editor files. An account found in more than one place shows once. A token is only ever used for its own account: the `oauth_token` at the top of a `hosts.yml` host block belongs to the active `gh` user and is never lent to another login.

- Once a second account is found, each account gets a card named `Copilot: <login>` (`Copilot: <login> (<host>)` for an enterprise host). The account the single card used to show keeps the original card, so its layout, pinned metrics, and cached organization stay put; any other account gets its own card and metrics.
- GitHub Enterprise Cloud hosts (`*.ghe.com`) are supported and use that host's own API (`https://api.<host>`). Self-hosted GitHub Enterprise Server hosts are ignored.
- A token with no known login (an editor entry without a `user`) can't be told apart from other accounts, so it only works while it is the only account.
- Restart OpenQuota after signing in to or out of an account.

### Setup

If usage doesn't appear, authenticate with the GitHub CLI:

```bash
brew install gh   # if needed
gh auth login     # choose GitHub.com and follow the prompts
```

Using Copilot in a supported editor is enough on its own — the editor writes the token to `apps.json`.

## Troubleshooting

- **"Sign in to GitHub Copilot…"** — no token was found. Sign in to Copilot in your editor, or run `gh auth login`.
- **"GitHub token invalid or expired"** — the token was rejected (401/403). Re-authenticate with `gh auth login`.
- **Meters show "No data" but the plan is shown** — expected on an org-managed Copilot Business/Enterprise seat whose response carries no personal `credits_used` and, if you aren't an org owner or billing manager, no org billing access either (GitHub doesn't expose per-seat quota otherwise, and org billing is admin-only). If you *are* an org admin and still see no Org Credits, make sure your token can list your orgs — the GitHub CLI token from `gh auth login` can; some editor-plugin tokens can't.

## Under the hood

`GET https://api.github.com/copilot_internal/user` with the standard Copilot client headers (API version `2025-04-01`). The response reports each bucket as percent *remaining*; the meters show percent *used*.

For org-managed seats (identified by the token-based-billing placeholder in that response), the provider additionally calls the public REST billing API: `GET /user/orgs` to list your organizations, then `GET /orgs/{org}/settings/billing/usage/summary` per org until one reports Copilot AI-credit usage. The matching org is remembered, so steady-state refreshes make a single extra call; it's re-discovered automatically if it stops answering.
