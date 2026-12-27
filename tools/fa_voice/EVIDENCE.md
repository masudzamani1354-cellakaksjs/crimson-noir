# Persian TTS evidence (cn-fa-voice, 2026-12-27)

## Gemini gemini-3.8-flash-tts, voice fa-ir-techagent-1, text «فردا ساعت هشت صبح می‌رسم خونه.» (neutral content)
Acoustic features (dur s, RMS dBFS, F0 median Hz, F0 std, voiced fraction) — feat.py autocorrelation:
| style | dur | rms | f0 med | f0 std | voiced | latency s |
|---|---|---|---|---|---|---|
| neutral | 2.60 | -18.4 | 210 | 53 | 0.46 | 3.54 |
| happy | 2.44 | -13.4 | 226 | 69 | 0.70 | 3.68 |
| sad | 3.62 | -22.0 | 187 | 40 | 0.56 | 3.45 |
| angry | 2.30 | -14.4 | 169 | 30 | 0.45 | 3.90 |
| whisper | 3.79 | -32.4 | (314) | 84 | 0.17 | 3.92 |
| excited | 2.73 | -12.2 | 320 | 78 | 0.62 | 3.72 |
| scared | 3.75 | -25.2 | 205 | 25 | 0.31 | 4.06 |
| sarcastic | 3.49 | -18.6 | 229 | 45 | 0.47 | 3.87 |
| tired | 3.69 | -22.0 | 174 | 48 | 0.57 | 4.11 |
| surprised | 2.46 | -15.3 | 271 | 104 | 0.62 | 3.71 |
| shy | 4.02 | -23.9 | 203 | 25 | 0.54 | 3.81 |
| cold | — quota hit | | | | | |
ASR (gemini-3.1-flash-lite, blind): all 5 checked transcribed exactly «فردا ساعت ۸ صبح می‌رسم خونه.»; the lite listener labelled all "neutral" (weak classifier).
Quota (live API error, 2026-12-27 ~07:30 IRST): "limit: 3 requests per minute on Free Tier" and "limit: 10 requests per day on Free Tier" for gemini-3.8-flash-tts.

## Edge (free, unofficial websocket)
voices list: fa-IR-DilaraNeural (F), fa-IR-FaridNeural (M), both "General" only.
mstts:express-as style='angry' → service closes with 1007 (no audio): no SSML styles.
Latency from sandbox (first audio / total): word «سلام» 0.48/0.62 s (Dilara), 0.46/0.61 (Farid); sentence 0.72/0.94 (Dilara), 0.62/0.90 (Farid).

## Piper fa_IR via sherpa-onnx 1.13.8 (python, sandbox aarch64 2 threads)
amir: load 0.74 s; word 0.05 s gen; sentence (3.3 s audio) 0.25 s gen. ganji: first gen 9.7 s (cold), then ~0.5 s.
sherpa-onnx 2.x removed espeak-ng (#4055): Piper needs 1.13.8 (last with espeak-ng, GPL-3).

## Notes
- Measurements were taken in the Hark sandbox on 2026-12-27 by the fa-voice work session; the WAVs and feat.py were scratch files and are not kept in the repo.
- What follows from them in the app: Edge (Dilara/Farid) is the free, unlimited default; Piper fa_IR through sherpa-onnx 1.13.8 is the offline voice; Gemini TTS is used only when the user picks a real emotion, cached 30 days, and its free-tier quota (10/day, 3/min) is shown to the user instead of a substitute voice.
- On Android the app carries two ONNX Runtimes side by side: VOICEVOX's (`libvoicevox_onnxruntime.so`, 1.17.3, renamed by build-apk) and sherpa-onnx's (`libonnxruntime.so`). See `.github/workflows/branch-check.yml` (job `apk-arm64`), which checks for duplicate .so names in the APK and reports both versions.

## Two ONNX Runtimes in one APK (branch-check run 52057845417, arm64 release build, 2026-12-27)
- `lib/arm64-v8a/`: `libonnxruntime.so` (sherpa-onnx 1.13.8, symbol version VERS_1.28.2, 22.2 MB) and `libvoicevox_onnxruntime.so` (VOICEVOX 1.17.3, VERS_1.17.3, 15.3 MB). Different file names → no Gradle "2 files found" merge conflict; no `pickFirst` needed and none added (a pickFirst would silently drop one runtime).
- Links: `libsherpa-onnx-c-api.so` NEEDs `libonnxruntime.so`; `libvoicevox_core.so` does not link an ORT at all (it dlopens `libvoicevox_onnxruntime.so` by name). Distinct symbol versions mean `OrtGetApiBase` from each library cannot bind to the other's.
- Not yet checked on a phone: both engines speaking in one session (no Android device/emulator in CI with these arm64 libs).
- Side effect: sherpa_onnx also packages armeabi-v7a and x86_64 libs even with `--target-platform android-arm64` (APK 178.8 MB); build-apk's split-per-ABI arm64 APK is what users get.
