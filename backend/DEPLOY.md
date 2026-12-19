# Deploying the Crimson Noir backend (Cloudflare Workers, free plan)

Nothing here has been deployed yet. Run these from `crimson-noir/backend/` on a computer with Node 20+.
No secret ever goes into `wrangler.toml` or git.

## 1. Install and sign in to Cloudflare

```bash
cd crimson-noir/backend
npm ci
npx wrangler login            # opens the browser; or set CLOUDFLARE_API_TOKEN for CI
npx wrangler whoami           # confirm the account
```

## 2. Create the KV namespace

```bash
npx wrangler kv namespace create CN_KV
```

It prints a block like:

```toml
[[kv_namespaces]]
binding = "CN_KV"
id = "0123456789abcdef0123456789abcdef"
```

Copy that `id` into `wrangler.toml`, replacing `REPLACE_WITH_KV_NAMESPACE_ID`. The id is not a secret.

## 3. Choose a one-time setup code and deploy

```bash
SETUP_CODE=$(openssl rand -hex 16)
echo "Setup code (save it until step 4 is done): $SETUP_CODE"
npx wrangler deploy --var SETUP_CODE:$SETUP_CODE
```

Wrangler prints the URL, e.g. `https://crimson-noir-api.<your-subdomain>.workers.dev`.

Notes:
- The setup code only works while no Gemini key is stored. After step 4 it's useless; rotating the key later needs the access token.
- A later `npx wrangler deploy` without `--var` removes `SETUP_CODE`, which is fine once setup is done.
- Optional, stricter: keep the code out of the dashboard by storing it as a secret instead:
  `npx wrangler secret put SETUP_CODE` (paste the code when asked), then a plain `npx wrangler deploy`.

## 4. Check the server, then do the one-time setup

```bash
API=https://crimson-noir-api.<your-subdomain>.workers.dev
curl -s $API/v1/ping
# → {"ok":true,"version":"1.0.0","time":"..."}
```

Setup stores the Gemini key in KV and returns the app's access token. The easiest way is the app's
Settings → "One-time setup" (server URL + setup code + Gemini key). With curl, read the key without
leaving it in your shell history:

```bash
read -s -p "Gemini API key: " GEMINI_KEY; echo
curl -s -X POST "$API/v1/setup" \
  -H 'content-type: application/json' \
  -d "{\"setup_code\":\"$SETUP_CODE\",\"gemini_key\":\"$GEMINI_KEY\"}"
unset GEMINI_KEY
# → {"access_token":"<long random token>","rotated":false,"key_check":{"kind":"ok"},...}
```

Put the `access_token` into the app (Settings → Access token). It is shown once; the server keeps
only its SHA-256 hash. If `key_check.kind` is `invalid_key`, the key was refused and nothing was stored.

Verify:

```bash
TOKEN='<access_token>'
curl -s $API/v1/health -H "X-CN-Token: $TOKEN"
curl -s -X POST $API/v1/translate -H "X-CN-Token: $TOKEN" -H 'content-type: application/json' \
  -d '{"text":"明日は雨が降るそうです。","direction":"auto","mode":"standard","want_literal":true}'
```

## Later: rotate the Gemini key

```bash
curl -s -X POST "$API/v1/setup" -H "X-CN-Token: $TOKEN" -H 'content-type: application/json' \
  -d "{\"gemini_key\":\"$NEW_GEMINI_KEY\"}"
```

This returns a NEW access token (the old one stops working); update the app.

## Optional: change the model order without redeploying

Default order: `gemini-3.1-flash-lite` → `gemma-4-31b-it` → `gemma-4-26b-a4b-it` → `gemini-3.5-flash-lite`.
While Gemma keeps answering 503 "high demand" (observed all day on 2026-12-19), putting 3.5 Flash-Lite
second avoids 15–60 s waits whenever 3.1 Flash-Lite fails:

```bash
npx wrangler kv key put --binding CN_KV --remote cfg:router \
  '["gemini-3.1-flash-lite","gemini-3.5-flash-lite","gemma-4-31b-it","gemma-4-26b-a4b-it"]'
# back to the default:
npx wrangler kv key delete --binding CN_KV --remote cfg:router
```

## Troubleshooting

| /v1/health or error `kind` | Meaning | Fix |
|---|---|---|
| `region_blocked` | Google refused the Worker's location (it runs near your VPN exit) | Try another VPN location, or enable Smart Placement in `wrangler.toml` and redeploy |
| `invalid_key` | Key revoked/invalid | Make a new key in Google AI Studio, rotate as above |
| `quota_exhausted` | Free daily quota used (resets at midnight Pacific ≈ 10:30/11:30 Tehran) | Wait, or let the router fall through to the next model |
| `model_overloaded` | Google 503 "high demand" | Temporary; router moves on automatically |
| `no_key` | Setup not done | Step 4 |

## Free-plan limits to know

- 100,000 requests/day, 10 ms CPU per request (the Worker mostly waits on Google, which doesn't count), 50 outgoing requests per incoming request (the Worker caps itself at 45).
- KV: 1,000 writes/day. The Worker coalesces stats (one write per minute at most per instance) and stops writing new cache entries when today's estimated writes reach 900 (`KV_WRITE_BUDGET`).
- Logs never contain user text.
