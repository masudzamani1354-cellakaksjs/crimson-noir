# Desktop (Windows / Linux) — branch status

Branch `wip/desktop`, merged into main 2026-12-27 (via merge/desktop-into-main). Workflow `.github/workflows/build-desktop.yml`
(push trigger on `wip/desktop` / `wip/desktop-*` — remove those branch entries when merging; only main publishes to the Release).

## Latest green run: 52065498583 on 3561764 (2026-12-27)
- assets, windows, linux: success. Screenshot tour 12/12 screens on both OS, "All tests passed".
- Engines on both: VOICEVOX TTS ok (2.21 s, 24 kHz), Mecari readings ok, voice-screen engine test «کار می‌کند ✓».
- Translator shows the server's real «توکن دسترسی نامعتبر است» (CI has no access token) — expected.
- Screenshots + logs: force-pushed branches `ci/desktop-shots-linux`, `ci/desktop-shots-windows`
  (artifact storage quota is full, so the "Upload screenshots/packages" artifact steps fail softly).

| package | bytes | sha256 |
|---|---|---|
| crimson-noir-windows-x64.zip | 105732910 | 73ba9cd3a736a3293c04ef0d3ff7ec99e51d112564b9cb14cfb260e9c3238765 |
| crimson-noir-windows-x64-setup.exe | 97168415 | 06a27c879fec1f75e5221a42b83a2824e87d9ebb9611d772866f3412b0453781 |
| crimson-noir-linux-x64.tar.gz | 105275129 | c8744d2c01aa984f6b120a0d7961ac6c40ba1329bb692e1229344df29e3119a8 |
| crimson-noir-linux-x64.AppImage | 103213560 | 3ddaa90e5dd03daddf0aef0f31e1e6f4b646ae91b8c46e07a20d2e4a3595b323 |

These branch-run files were not kept (artifact quota); the build on main publishes fresh ones to Release `latest`
with `SHA256SUMS-desktop-<os>.txt`.

## Done in this round
- Linux tour fixed: it waited a fixed 9 s for the intro; under Xvfb (software GL, debug build) the intro was still on
  screen and its hand-over to Home replaced `/translator` -> "No element". The tour now waits for the splash to leave,
  Linux waits x3, screenshots wait for Xvfb to catch up (OS capture was a frame behind).
- Intro ends after 3x its length in real time on machines that draw only a few frames a second.
- Desktop wording: voice settings / voice labels say «روی دستگاه» / «صدای دستگاه» off Android (`deviceFa`, `onDeviceFa`
  in `core/platform/desktop.dart`); settings token note names the platform's store instead of the phone Keystore.

## Open / minor
- (fixed at merge into main) Packs screen descriptions now use `onDeviceFa` («روی دستگاه» off Android).
- (fixed at merge into main) Stroke practice: when the reading row (romaji + «تلفظ» + play) is shown (height >= 720), the header leaves out its kana romaji and play button, so they are no longer shown twice.
- Linux release first-launch shot at 6 s is the empty dark window before the intro's first frame.
