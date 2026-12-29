#!/usr/bin/env bash
# Publish the Academy packs to the backend KV as pack:academy-<name> (base64 of the JSON) + packmeta:academy-<name>,
# served by GET /v1/packs/academy-<name> and merged into the bundled pack by the app (learn_pack.dart, «جدید» badges).
# Course packs: course_ja → academy-course-ja (Persian side), course_fa → academy-course-fa (Japanese side).
# Never touches cfg:* keys.   CLOUDFLARE_ACCOUNT_ID=... tools/academy/upload_packs.sh [name ...]
set -euo pipefail
cd "$(dirname "$0")/../../backend"
NS_ID=$(grep -A2 'binding *= *"CN_KV"' wrangler.toml | sed -n 's/.*id *= *"\([^"]*\)".*/\1/p' | head -1)
[ -n "$NS_ID" ] || { echo "KV namespace id not found in wrangler.toml" >&2; exit 1; }
tmp=$(mktemp -d "${CN_TMPDIR:-$PWD}/.packup.XXXXXX"); trap 'rm -rf "$tmp"' EXIT   # not /tmp (sandbox wipes it)
names=("$@"); [ ${#names[@]} -gt 0 ] || names=(particles verbs keigo culture ency fa_course course_ja course_fa)
for n in "${names[@]}"; do
  f="../app/assets/content/$n.json"
  key="academy-${n//_/-}"
  ver=$(python3 -c "import json,sys;print(json.load(open(sys.argv[1]))['version'])" "$f")
  sha=$(sha256sum "$f" | cut -d' ' -f1); bytes=$(stat -c %s "$f")
  base64 -w0 "$f" > "$tmp/$key.b64"
  npx --yes wrangler@4 kv key put --namespace-id "$NS_ID" --remote "pack:$key" --path "$tmp/$key.b64"
  npx --yes wrangler@4 kv key put --namespace-id "$NS_ID" --remote "packmeta:$key" \
    "{\"version\":$ver,\"sha256\":\"$sha\",\"bytes\":$bytes,\"content_type\":\"application/json; charset=utf-8\"}"
  rm -f "$tmp/$key.b64"; echo "$key v$ver $bytes B sha256 $sha"
done
