// Same-speaker style blend («ترکیب دو حالت»): a real morph, done the way VOICEVOX ENGINE's synthesis_morphing does
// it (voicevox_engine/morphing/morphing.py). The on-device VOICEVOX CORE 0.17.1 C API has no morphing call, so:
//   1. one AudioQuery is made for the text with the BASE style (so both renditions have identical timing),
//   2. it is synthesised with the base style and with the second style (voicevox_synthesizer_synthesis),
//   3. both waves are analysed with the WORLD vocoder (M. Morise, modified BSD) — F0 (DIO + StoneMask), spectral
//      envelope (CheapTrick), aperiodicity (D4C) — and resynthesised with the base F0 and aperiodicity and the
//      envelopes mixed linearly: sp = base·(1−r) + second·r.
// Difference from the engine: DIO + StoneMask at 5 ms frames instead of Harvest at 1 ms (about 3–5× faster on
// the phone; Harvest stays available through [WorldMorph.morph]'s `harvest`).
// Native: libcn_world.so (native/world/build.sh; WORLD + cn_world_morph.cpp), shipped in jniLibs/arm64-v8a by CI
// with the marker assets/voicevox/world.txt. Only styles of ONE speaker are blended, as the VOICEVOX characters'
// terms allow (permitted_synthesis_morphing SELF_ONLY / ALL); a speaker that forbids it is never offered.
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

typedef _VerN = Int32 Function();
typedef _VerD = int Function();
typedef _MorphN = Int32 Function(Pointer<Double>, Pointer<Double>, Int32, Int32, Double, Int32, Double, Pointer<Double>);
typedef _MorphD = int Function(Pointer<Double>, Pointer<Double>, int, int, double, int, double, Pointer<Double>);

class WorldMorph {
  WorldMorph._(DynamicLibrary lib)
      : version = lib.lookupFunction<_VerN, _VerD>('cn_world_version')(),
        _morph = lib.lookupFunction<_MorphN, _MorphD>('cn_world_morph');

  factory WorldMorph.open([String path = 'libcn_world.so']) => WorldMorph._(DynamicLibrary.open(path));

  final int version;
  final _MorphD _morph;

  /// Blends [target] into [base] (same length, same timing, mono, [fs] Hz) by [rate] (0 = base, 1 = target's
  /// spectral envelope with the base pitch). Returns the morphed samples (same length).
  Float32List morph(Float32List base, Float32List target, int fs, double rate, {bool harvest = false, double framePeriodMs = 5}) {
    final n = base.length < target.length ? base.length : target.length;
    if (n == 0) return Float32List(0);
    final a = malloc<Double>(n), b = malloc<Double>(n), o = malloc<Double>(n);
    try {
      final av = a.asTypedList(n), bv = b.asTypedList(n);
      for (var i = 0; i < n; i++) {
        av[i] = base[i];
        bv[i] = target[i];
      }
      final rc = _morph(a, b, n, fs, rate.clamp(0.0, 1.0), harvest ? 1 : 0, framePeriodMs, o);
      if (rc != 0) throw StateError('WORLD morph failed ($rc)');
      final ov = o.asTypedList(n);
      final out = Float32List(n);
      for (var i = 0; i < n; i++) {
        final x = ov[i];
        out[i] = x > 1 ? 1 : (x < -1 ? -1 : x);
      }
      return out;
    } finally {
      malloc.free(a);
      malloc.free(b);
      malloc.free(o);
    }
  }
}

/// VOICEVOX characters whose terms forbid synthesis morphing (voicevox_resource character_info metas.json,
/// permitted_synthesis_morphing = NOTHING). Every other character allows at least its own styles (SELF_ONLY/ALL).
const Set<String> kNoMorphSpeakers = {'Voidoll'};

/// Styles never offered in the blend: seductive styles (user rule — the blend must never make a seductive
/// version of any character) and any style whose name marks a childlike persona.
const Set<String> kNoMixStyles = {'セクシー', 'ロリ'};

/// True when [styleA] and [styleB] of [speaker] may be blended.
bool canMixStyles(String speaker, String styleA, String styleB) =>
    !kNoMorphSpeakers.contains(speaker) && styleA != styleB && !kNoMixStyles.contains(styleA) && !kNoMixStyles.contains(styleB);


/// Cheerful / playful VOICEVOX styles (tagged in the picker).
const Set<String> kCheerfulStyles = {'あまあま', '甘々', '喜び', 'わーい', 'たのしい', '明るい', 'うきうき', '元気', '楽々', 'ぶりっ子', '熱血', '覚醒'};

/// Whisper styles (tagged in the picker).
const Set<String> kWhisperStyles = {'ささやき', '囁き', 'ヒソヒソ', '内緒話'};

/// The tag shown on a style chip: «شاد / بازیگوش» or «نجوا», else null.
String? styleTagFa(String styleName) => kCheerfulStyles.contains(styleName) ? '😊 شاد/بازیگوش' : (kWhisperStyles.contains(styleName) ? '🤫 نجوایی' : null);
