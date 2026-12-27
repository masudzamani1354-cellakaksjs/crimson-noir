#!/usr/bin/env bash
# Builds Crimson Noir's offline data assets from official sources.
#
#   data/build_assets.sh            # download (cached in data/.cache) + build
#   CN_DATA_CACHE=/tmp/c data/build_assets.sh
#
# Output (generated, git-ignored, built in CI):
#   app/assets/db/dict.sqlite.gz    JMdict + KANJIDIC2 + KanjiVG strokes + JLPT, gzip -9
#   app/assets/db/dict.version      content hash; the app re-extracts the database when it changes
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
CACHE="${CN_DATA_CACHE:-$HERE/.cache}"
OUT_DIR="$ROOT/app/assets/db"
mkdir -p "$CACHE" "$OUT_DIR"

# ---- pinned sources -------------------------------------------------------------------------
# EDRDG files are rolling (updated daily); KanjiVG and the JLPT lists are pinned.
JMDICT_URL="http://ftp.edrdg.org/pub/Nihongo/JMdict_e_examp.gz"     # JMdict_e + Tatoeba examples
JMDICT_FALLBACK_URL="http://ftp.monash.edu/pub/nihongo/JMdict_e_examp.gz"
KANJIDIC_URL="http://www.edrdg.org/kanjidic/kanjidic2.xml.gz"
KANJIDIC_FALLBACK_URL="http://ftp.edrdg.org/pub/Nihongo/kanjidic2.xml.gz"
KANJIVG_TAG="${KANJIVG_TAG:-r20260714}"
KANJIVG_URL="https://github.com/KanjiVG/kanjivg/releases/download/${KANJIVG_TAG}/kanjivg-${KANJIVG_TAG#r}-main.zip"
JLPT_VOCAB_REV="b062d4e38c4bdd0950ae1d4ec55f04b176182e03"   # github.com/stephenmk/yomitan-jlpt-vocab
JLPT_KANJI_REV="00fd7079c3890f430759536f91aa5e854ec0ca4f"   # github.com/davidluzgouveia/kanji-data
JLPT_VOCAB_BASE="https://raw.githubusercontent.com/stephenmk/yomitan-jlpt-vocab/${JLPT_VOCAB_REV}/original_data"
JLPT_KANJI_URL="https://raw.githubusercontent.com/davidluzgouveia/kanji-data/${JLPT_KANJI_REV}/kanji.json"
FURIGANA_TAG="${FURIGANA_TAG:-2.3.1+2026-11-25}"                     # github.com/Doublevil/JmdictFurigana
FURIGANA_URL="https://github.com/Doublevil/JmdictFurigana/releases/download/${FURIGANA_TAG/+/%2B}/JmdictFurigana.json.tar.gz"

fetch() { # fetch URL DEST [FALLBACK_URL] — skip when cached and non-empty
  local url="$1" dest="$2" fb="${3:-}"
  if [[ -s "$dest" && -z "${CN_REFRESH:-}" ]]; then echo "cached  $(basename "$dest")"; return; fi
  echo "fetch   $url"
  if ! curl -fsSL --retry 4 --retry-delay 5 --connect-timeout 30 -o "$dest.part" "$url"; then
    [[ -n "$fb" ]] || { echo "download failed: $url" >&2; exit 1; }
    echo "retry   $fb"
    curl -fsSL --retry 4 --retry-delay 5 --connect-timeout 30 -o "$dest.part" "$fb"
  fi
  mv "$dest.part" "$dest"
}

fetch "$JMDICT_URL" "$CACHE/JMdict_e_examp.gz" "$JMDICT_FALLBACK_URL"
fetch "$KANJIDIC_URL" "$CACHE/kanjidic2.xml.gz" "$KANJIDIC_FALLBACK_URL"
fetch "$KANJIVG_URL" "$CACHE/kanjivg-main.zip"
for n in 1 2 3 4 5; do fetch "$JLPT_VOCAB_BASE/n$n.csv" "$CACHE/n$n.csv"; done
fetch "$JLPT_KANJI_URL" "$CACHE/kanji.json"
fetch "$FURIGANA_URL" "$CACHE/JmdictFurigana.json.tar.gz"

# sanity checks on what we downloaded
gzip -t "$CACHE/JMdict_e_examp.gz"
gzip -t "$CACHE/kanjidic2.xml.gz"
python3 -c "import zipfile,sys; zipfile.ZipFile(sys.argv[1]).testzip()" "$CACHE/kanjivg-main.zip"
python3 -c "import tarfile,sys; tarfile.open(sys.argv[1]).getmembers()" "$CACHE/JmdictFurigana.json.tar.gz"

# Persian glosses for the common JMdict words (tools/dict_fa, workflow dict-fa.yml): a release asset pinned by
# data/dict_fa.lock.json (asset name + sha256). The repo is private, so the asset is fetched with `gh` and the
# workflow's token when available. Without a lock file the dictionary is built with English glosses only.
DICT_FA_LOCK="$HERE/dict_fa.lock.json"
if [[ -f "$DICT_FA_LOCK" ]]; then
  read -r DICT_FA_ASSET DICT_FA_SHA DICT_FA_TAG < <(python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print(d['asset'], d['sha256'], d.get('tag', 'dict-fa-data'))" "$DICT_FA_LOCK")
  DICT_FA_FILE="$CACHE/$DICT_FA_ASSET"
  if [[ ! -s "$DICT_FA_FILE" ]] || ! echo "$DICT_FA_SHA  $DICT_FA_FILE" | sha256sum -c --status -; then
    rm -f "$DICT_FA_FILE"
    if command -v gh >/dev/null && [[ -n "${GH_TOKEN:-${GITHUB_TOKEN:-}}" ]]; then
      echo "fetch   release $DICT_FA_TAG/$DICT_FA_ASSET (gh)"
      GH_TOKEN="${GH_TOKEN:-$GITHUB_TOKEN}" gh release download "$DICT_FA_TAG" -R "${GITHUB_REPOSITORY:-masudzamani1354-cellakaksjs/crimson-noir}" -p "$DICT_FA_ASSET" -D "$CACHE" --clobber
    else
      fetch "https://github.com/${GITHUB_REPOSITORY:-masudzamani1354-cellakaksjs/crimson-noir}/releases/download/$DICT_FA_TAG/$DICT_FA_ASSET" "$DICT_FA_FILE"
    fi
  else
    echo "cached  $DICT_FA_ASSET"
  fi
  echo "$DICT_FA_SHA  $DICT_FA_FILE" | sha256sum -c --status - || { echo "dict_fa: sha256 mismatch for $DICT_FA_ASSET (data/dict_fa.lock.json)" >&2; exit 1; }
  export CN_DICT_FA="$DICT_FA_FILE"
fi

if [[ -n "${CN_FETCH_ONLY:-}" ]]; then echo "fetch only: done"; exit 0; fi

cat > "$CACHE/sources.json" <<JSON
{
  "jmdict": {"url": "$JMDICT_URL", "license": "CC BY-SA 4.0 (EDRDG)", "fetched": "$(date -u -r "$CACHE/JMdict_e_examp.gz" +%Y-%m-%d)"},
  "kanjidic2": {"url": "$KANJIDIC_URL", "license": "CC BY-SA 4.0 (EDRDG)"},
  "kanjivg": {"url": "$KANJIVG_URL", "license": "CC BY-SA 3.0 (Ulrich Apel, KanjiVG)"},
  "jlpt_vocab": {"url": "$JLPT_VOCAB_BASE", "license": "CC BY-SA 4.0; lists by Jonathan Waller (tanos.co.uk, CC BY)"},
  "jlpt_kanji": {"url": "$JLPT_KANJI_URL", "license": "MIT (David Luz Gouveia); levels from Jonathan Waller"},
  "jmdict_furigana": {"url": "$FURIGANA_URL", "license": "CC BY-SA 4.0 (Doublevil/JmdictFurigana, derived from JMdict)"}
}
JSON

# ---- build ----------------------------------------------------------------------------------
python3 "$HERE/hepburn.py"   # converter self-test
BUILD_DIR="$(mktemp -d)"; trap 'rm -rf "$BUILD_DIR"' EXIT
TMP_DB="$BUILD_DIR/dict.sqlite"   # local disk: SQLite on network filesystems is slow
python3 "$HERE/build_dict.py" --cache "$CACHE" --out "$TMP_DB"

# quick integrity + content checks
python3 - "$TMP_DB" <<'PY'
import sqlite3, sys
db = sqlite3.connect(sys.argv[1])
assert db.execute("PRAGMA integrity_check").fetchone()[0] == "ok"
def one(q, *a):
    r = db.execute(q, a).fetchone()
    assert r is not None, q
    return r
assert one("SELECT romaji FROM form WHERE text='がっこう'")[0] == "gakkō"
assert one("SELECT f.romaji FROM form f JOIN form k ON k.entry_id=f.entry_id AND k.kind=0 WHERE k.text='小売' AND f.text='こうり'")[0] == "kouri"
assert one("SELECT f.romaji FROM form f JOIN form k ON k.entry_id=f.entry_id AND k.kind=0 WHERE k.text='湖' AND f.text='みずうみ'")[0] == "mizuumi"
assert one("SELECT count(*) FROM entry")[0] > 150000
assert one("SELECT count(*) FROM stroke")[0] > 6000
assert one("SELECT count(*) FROM kanji WHERE jlpt IS NOT NULL")[0] > 2000
# every graded (school / jōyō / jinmeiyō) and frequency-ranked kanji has Persian meanings (data/kanji_fa.json)
no_fa = [r[0] for r in db.execute("SELECT literal FROM kanji WHERE (grade IS NOT NULL OR freq IS NOT NULL) "
                                  "AND (meanings_fa IS NULL OR meanings_fa = '')")]
assert not no_fa, f"graded/freq kanji without Persian meanings ({len(no_fa)}): {''.join(no_fa[:80])} — run data/gen_kanji_fa.py"
assert one("SELECT count(*) FROM kanji WHERE grade IS NOT NULL OR freq IS NOT NULL")[0] > 3000
assert one("SELECT rowid FROM gloss_fts WHERE gloss_fts MATCH 'school' LIMIT 1")
assert one("SELECT count(*) FROM stroke WHERE ch IN ('あ','ア','学')")[0] == 3
print("checks  ok")
PY

# golden romaji sentences vs this JMdict + hepburn.py (warning only: JMdict is a rolling release)
python3 "$HERE/check_golden.py" "$TMP_DB" "$CACHE" | tail -3 || echo "WARNING golden romaji data disagrees with this JMdict build"

# The romaji engine's generated tables come from this database + JmdictFurigana. They are committed;
# CN_REGEN_TABLES=1 rewrites them (after a JMdict update), otherwise a difference is only reported.
for gen in counter_readings reading_tables; do
  if [[ $gen == counter_readings ]]; then python3 "$HERE/gen_counter_readings.py" "$TMP_DB" > "$BUILD_DIR/$gen.g.dart"
  else python3 "$HERE/gen_reading_tables.py" "$TMP_DB" "$CACHE" > "$BUILD_DIR/$gen.g.dart"; fi
  if [[ -n "${CN_REGEN_TABLES:-}" ]]; then cp "$BUILD_DIR/$gen.g.dart" "$ROOT/app/lib/romaji/$gen.g.dart"; echo "tables  $gen.g.dart regenerated"
  elif ! cmp -s "$BUILD_DIR/$gen.g.dart" "$ROOT/app/lib/romaji/$gen.g.dart"; then echo "NOTE    $gen.g.dart differs from this JMdict build (rerun with CN_REGEN_TABLES=1)"; fi
done

# Google Mecari pitch accent for the kanji example words (optional: needs `pip install pymecari==0.4.0`; the
# model downloads once into $MECARI_MODELS_DIR or tools/mecari/.models). Without it the app shows no pitch there.
if python3 -c "import pymecari" 2>/dev/null; then
  python3 "$ROOT/tools/mecari/dict_pitch.py" "$TMP_DB" || echo "WARNING Mecari pitch for example words failed; dictionary built without it"
else
  echo "NOTE    pymecari not installed: no Mecari pitch for kanji example words"
fi

gzip -9 -n -c "$TMP_DB" > "$OUT_DIR/dict.sqlite.gz.part"
mv "$OUT_DIR/dict.sqlite.gz.part" "$OUT_DIR/dict.sqlite.gz"
sha256sum "$OUT_DIR/dict.sqlite.gz" | cut -c1-16 > "$OUT_DIR/dict.version"

echo "------------------------------------------------------------"
python3 - "$TMP_DB" "$OUT_DIR/dict.sqlite.gz" <<'PY'
import os, sys
print(f"dict.sqlite      {os.path.getsize(sys.argv[1]) / 1e6:6.1f} MB (on device after first launch)")
print(f"dict.sqlite.gz   {os.path.getsize(sys.argv[2]) / 1e6:6.1f} MB (bundled in the APK)")
PY
echo "version          $(cat "$OUT_DIR/dict.version")"
