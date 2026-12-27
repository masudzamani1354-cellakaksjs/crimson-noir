#!/usr/bin/env bash
# Screenshots/logs of a CI run to a git branch (the repository's artifact storage quota is full).
#   tools/desktop/push_shots.sh <dir> <branch> <subdir|.> reset|append "<RUN.txt line>"
# reset : the branch becomes one fresh commit with <dir> (force-push).
# append: <dir> is added under <subdir> on top of the branch (retried: several matrix jobs append at once).
# Needs GH_TOKEN (github.token with contents: write) and GITHUB_REPOSITORY. Files over 8 MB are skipped.
set -euo pipefail
src="$(cd "${1:?dir}" && pwd)"; branch="${2:?branch}"; sub="${3:?subdir}"; mode="${4:?reset|append}"; note="${5:-}"
url="https://x-access-token:${GH_TOKEN:?}@github.com/${GITHUB_REPOSITORY:?}.git"
for i in 1 2 3 4 5 6; do
  d="$(mktemp -d)"
  cd "$d"
  git init -q
  git checkout -q -b "$branch"
  if [[ $mode == append ]] && git fetch -q --depth 1 "$url" "$branch" 2>/dev/null; then git reset -q --hard FETCH_HEAD; fi
  [[ $sub == . ]] || rm -rf "$sub"
  mkdir -p "$sub"
  (cd "$src" && find . -type f -size -8M -print0) | while IFS= read -r -d '' f; do
    mkdir -p "$sub/$(dirname "$f")"; cp "$src/$f" "$sub/$f"
  done
  [[ -n $note ]] && echo "$note" >> "$sub/RUN.txt"
  git add -A
  git -c user.name=github-actions -c user.email=41898282+github-actions[bot]@users.noreply.github.com commit -qm "shots: $note" || true
  if [[ $mode == reset ]]; then git push -q -f "$url" "HEAD:refs/heads/$branch"; echo "pushed $branch"; exit 0; fi
  if git push -q "$url" "HEAD:refs/heads/$branch"; then echo "pushed $branch/$sub"; exit 0; fi
  echo "push raced, retry $i"; sleep $((i * 7))
done
exit 1
