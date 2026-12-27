#!/usr/bin/env bash
# Publish the slang packs to the backend KV (pack:<name> = base64 of the JSON, packmeta:<name> = version/sha256/size),
# from the committed app/assets/content/slang_{ja,fa}.json. Never touches cfg:* keys.
#   CLOUDFLARE_ACCOUNT_ID=... tools/slang/upload_packs.sh
set -euo pipefail
cd "$(dirname "$0")/../../backend"
NS_ID=$(grep -A2 'binding *= *"CN_KV"' wrangler.toml | sed -n 's/.*id *= *"\([^"]*\)".*/\1/p' | head -1)
[ -n "$NS_ID" ] || { echo "KV namespace id not found in wrangler.toml" >&2; exit 1; }
for name in slang-ja slang-fa kinaye-ja kinaye-fa proverb-ja proverb-fa; do
  f="../app/assets/content/${name/-/_}.json"
  ver=$(python3 -c "import json,sys;print(json.load(open(sys.argv[1]))['version'])" "$f")
  sha=$(sha256sum "$f" | cut -d' ' -f1)
  bytes=$(stat -c %s "$f")
  base64 -w0 "$f" > "/tmp/$name.b64"
  npx wrangler kv key put --namespace-id "$NS_ID" --remote "pack:$name" --path "/tmp/$name.b64"
  npx wrangler kv key put --namespace-id "$NS_ID" --remote "packmeta:$name" \
    "{\"version\":$ver,\"sha256\":\"$sha\",\"bytes\":$bytes,\"content_type\":\"application/json; charset=utf-8\"}"
  rm -f "/tmp/$name.b64"
  echo "$name v$ver $bytes B sha256 $sha"
done
