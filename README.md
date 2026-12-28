# Crimson Noir

A Japanese ⇄ Persian translator and learning app for Android (Flutter), with a Cloudflare Worker backend.
See `ARCHITECTURE.md` and `SPEC.md`.

## Building the APK (GitHub Actions)

`.github/workflows/build-apk.yml` runs on every push to `main` and on demand (Actions → build-apk → Run workflow). It:

1. builds the offline data with `data/build_assets.sh` (JMdict, KANJIDIC2, KanjiVG, JLPT lists → `app/assets/db/dict.sqlite.gz`),
2. runs `flutter analyze` and `flutter test`,
3. builds a universal APK plus split APKs (arm64-v8a, armeabi-v7a, x86_64),
4. uploads them as an artifact and to the GitHub Release tagged **`latest`**.

Which APK: most phones take `crimson-noir-arm64-v8a.apk`. If unsure, use `crimson-noir-universal.apk`.

## Release signing (read this before your first update)

Android installs an update over the existing app **only if both are signed with the same key**. If the key changes,
you have to uninstall the old app first, which deletes its local data (history, saved words).

The release key lives **only in repository secrets**: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`,
`ANDROID_KEY_ALIAS` (optional, default `crimsonnoir`), `ANDROID_KEY_PASSWORD` (optional, defaults to the store password).
The workflow never generates, uploads or caches a keystore (the repository is public). Without those secrets (for
example in a fork) the APK is debug-signed and is not published to the Release.

## Offline data

`data/build_assets.sh` downloads official sources into `data/.cache` and builds `app/assets/db/dict.sqlite.gz`
(gzip; the app extracts it to its private storage on first launch). Generated files are git-ignored. Run it locally
before `flutter run` if you want the dictionary and stroke data in a debug build. Sources and licenses are listed in
`app/assets/db/SOURCES.md`.

## License

Crimson Noir is free software under the GNU General Public License v3.0 or later (`LICENSE`); the app links
espeak-ng (GPL-3.0) through sherpa-onnx for its offline Persian voice. Data, voices, fonts and engines keep their own
licenses and credits: see `THIRD_PARTY_NOTICES.md` and `app/assets/db/SOURCES.md`.
