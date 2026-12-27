// Device tier (audit 2026-12-27): one place that knows how much this phone can take, so long sessions stay smooth
// on 2–3 GB phones and older Android versions. Filled from MainActivity's "crimson_noir/device" channel; on other
// platforms (tests, desktop) it falls back to the host's core count and assumes a normal device.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum DeviceKind { low, normal }

class DeviceTier {
  const DeviceTier({this.sdkInt = 0, this.totalMemMb = 0, this.lowRamFlag = false, this.abis = const [], this.cores = 4});

  /// Android API level (0 when unknown / not Android).
  final int sdkInt;

  /// Total RAM in MB (0 when unknown).
  final int totalMemMb;

  /// ActivityManager.isLowRamDevice.
  final bool lowRamFlag;
  final List<String> abis;
  final int cores;

  /// Phones with this much RAM or less get the light settings.
  static const lowRamMb = 3072;

  bool get lowRam => lowRamFlag || (totalMemMb > 0 && totalMemMb <= lowRamMb);

  /// No 64-bit ABI: the on-device VOICEVOX engine and Mecari are arm64-only, so only online voices work.
  bool get is32BitOnly => abis.isNotEmpty && !abis.any((a) => a.contains('64'));

  /// Low tier: little RAM, or Android older than 12 (API 31) — those phones are usually the slow ones too.
  DeviceKind get kind => lowRam || (sdkInt > 0 && sdkInt < 31) ? DeviceKind.low : DeviceKind.normal;
  bool get isLow => kind == DeviceKind.low;

  /// ONNX Runtime threads for the on-device voice: 2 on the low tier, else half the cores (1..4).
  int get engineThreads => isLow ? 2 : (cores ~/ 2).clamp(1, 4);

  /// Multiplier for in-memory caches (audio, outlines, readings).
  double get cacheScale => isLow ? 0.5 : 1.0;

  /// Load the chosen voice model at start-up (normal) or only on first use (low: keeps start-up and RAM light).
  bool get warmUpVoiceAtStart => !isLow;

  /// VOICEVOX models kept loaded at once (each holds tens to hundreds of MB of ONNX sessions).
  int get maxLoadedVoiceModels => lowRam ? 2 : 3;

  /// Scale a cache size by [cacheScale], never below [min].
  int scaled(int n, {int min = 8}) => (n * cacheScale).round().clamp(min, n);

  static DeviceTier _i = DeviceTier(cores: _hostCores());
  static DeviceTier get I => _i;

  @visibleForTesting
  static set debugOverride(DeviceTier t) => _i = t;

  static int _hostCores() {
    try {
      return kIsWeb ? 4 : Platform.numberOfProcessors;
    } catch (_) {
      return 4;
    }
  }

  static const _channel = MethodChannel('crimson_noir/device');

  /// Reads the device info once (Android); never throws and never waits more than a second.
  static Future<DeviceTier> load() async {
    if (kIsWeb || !Platform.isAndroid) return _i;
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('info').timeout(const Duration(seconds: 1));
      if (m != null) {
        _i = DeviceTier(
          sdkInt: (m['sdkInt'] as num?)?.toInt() ?? 0,
          totalMemMb: (m['totalMemMb'] as num?)?.toInt() ?? 0,
          lowRamFlag: m['lowRam'] == true,
          abis: [for (final a in (m['abis'] as List?) ?? const []) '$a'],
          cores: (m['cores'] as num?)?.toInt() ?? _hostCores(),
        );
        debugPrint('[tier] api ${_i.sdkInt}, ${_i.totalMemMb} MB, lowRam ${_i.lowRam}, ${_i.kind.name}, abis ${_i.abis}');
      }
    } catch (e) {
      debugPrint('[tier] device info unavailable: $e');
    }
    return _i;
  }
}
