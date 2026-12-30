// Downloads audit (2026-12-30): everything the user downloads works at once, without restarting the app.
//  • voice packs (Piper fa, VOICEVOX ja, Mecari, Irodori): installed state flips the moment the download ends, and a
//    downloaded voice can be made the voice in use with one tap («استفاده کن» / 「使う」);
//  • content packs (slang / kinaye / proverb are covered in slang_pack_test.dart; course, cooking, laws, culture,
//    encyclopedia go through LearnPacks): a merged update bumps LearnPacks.revision, and the encyclopedia bodies
//    are read again on the next article;
//  • the offline speech-recognition model (Linux mic): usable right after its download (asr_model_test.dart).
import 'dart:async';

import 'package:crimson_noir/audio/fa/fa_voices.dart';
import 'package:crimson_noir/audio/packs.dart';
import 'package:crimson_noir/features/ency/ency_body.dart';
import 'package:crimson_noir/features/learn/learn_pack.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Backend implements PackBackend {
  final have = <String>{};
  @override
  Future<bool> installed(PackFile f) async => have.contains(f.name);
  @override
  Future<void> fetch(PackFile f, void Function(double) progress) async {
    progress(0.5);
    have.add(f.name);
    progress(1);
  }

  @override
  Future<void> remove(PackFile f) async => have.remove(f.name);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a Persian offline voice is installed the moment its download ends and «use now» switches to it', () async {
    SharedPreferences.setMockInitialValues({});
    final fa = FaVoicePrefs.memory();
    final ganji = piperPack(piperVoiceById('ganji')!);
    final m = PackManager(backend: _Backend(), packs: [ganji]);
    await m.refresh();
    expect(m.isInstalled(ganji.id), isFalse);
    expect(await m.useNow(ganji, fa: fa), isFalse, reason: 'nothing to switch before the download');
    await m.install(ganji);
    expect(m.isInstalled(ganji.id), isTrue);
    expect(m.state(ganji), PackState.installed);
    expect(m.canUseNow(ganji), isTrue);
    expect(await m.useNow(ganji, fa: fa), isTrue);
    // the engine stays «خودکار»: online the Iranian Edge voice reads, offline this Piper voice (never Piper-only)
    expect(fa.engine, FaEngine.auto);
    expect(fa.piperVoice, 'ganji');
    expect(fa.piperVoiceChosen, isTrue);
  });

  test('the Japanese offline voice pack turns the on-device engine on with «use now»', () async {
    final ja = kDownloadPacks.firstWhere((p) => p.id == voicePackId);
    final m = PackManager(backend: _Backend(), packs: [ja]);
    await m.install(ja);
    bool? on;
    expect(await m.useNow(ja, setOnDevice: (v) async => on = v), isTrue);
    expect(on, isTrue);
  });

  test('Mecari / Irodori need no switch (they are used as soon as they are on disk)', () async {
    final mec = kDownloadPacks.firstWhere((p) => p.id == mecariPackId);
    final m = PackManager(backend: _Backend(), packs: [mec]);
    await m.install(mec);
    expect(m.isInstalled(mec.id), isTrue);
    expect(m.canUseNow(mec), isFalse);
  });

  test('encyclopedia bodies are read again after a content update (no restart)', () async {
    var loads = 0;
    EncyBodies.reset();
    EncyBodies.loaderOverride = () async {
      loads++;
      return {
        'a': [
          {'h': 'v$loads'},
        ],
      };
    };
    expect((await EncyBodies.of('a')).single['h'], 'v1');
    expect((await EncyBodies.of('a')).single['h'], 'v1', reason: 'kept while nothing changed');
    LearnPacks.revision.value++;
    expect((await EncyBodies.of('a')).single['h'], 'v2');
    expect(loads, 2);
    EncyBodies.reset();
  });
}
