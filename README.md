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

The workflow picks a key in this order:

1. **Repository secrets** (recommended): `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`,
   `ANDROID_KEY_ALIAS` (optional, default `crimsonnoir`), `ANDROID_KEY_PASSWORD` (optional, defaults to the store password).
2. The keystore the workflow **generated on an earlier run**, kept as the artifact `release-keystore`
   (re-uploaded on every run, so it lasts as long as a build runs at least every 90 days).
3. Otherwise it **generates a new keystore** (RSA 4096, PKCS12, random password) and uploads it as `release-keystore`.
   If even that fails, the APK is signed with a temporary debug key, which does not allow updates.

To make the key permanent after the first build: download the `release-keystore` artifact from that run, then add
repository secrets (Settings → Secrets and variables → Actions):

- `ANDROID_KEYSTORE_BASE64` = contents of `release.jks.base64.txt`
- `ANDROID_KEYSTORE_PASSWORD` = `storePassword` from `key.properties`
- `ANDROID_KEY_ALIAS` = `crimsonnoir`

Keep a private copy of the artifact. In a **public** repository, any signed-in GitHub user can download workflow
artifacts, so move the key into secrets right away and delete the `release-keystore` artifact afterwards.

## Offline data

`data/build_assets.sh` downloads official sources into `data/.cache` and builds `app/assets/db/dict.sqlite.gz`
(gzip; the app extracts it to its private storage on first launch). Generated files are git-ignored. Run it locally
before `flutter run` if you want the dictionary and stroke data in a debug build. Sources and licenses are listed in
`app/assets/db/SOURCES.md`.
