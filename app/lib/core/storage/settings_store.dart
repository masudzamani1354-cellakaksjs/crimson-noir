import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_client.dart';
import '../platform/desktop.dart';

/// Secret storage abstraction (flutter_secure_storage in the app, in-memory in tests).
abstract class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String? value);
}

class SecureSecretStore implements SecretStore {
  const SecureSecretStore();
  static const _s = FlutterSecureStorage();
  /// Linux: flutter_secure_storage goes through libsecret, and with no Secret Service on the session bus (no
  /// gnome-keyring / KWallet, e.g. a bare window manager or a CI desktop) the plugin throws a C++ LibsecretError
  /// that aborts the whole app before Dart can catch it. So the keyring is used only when the bus has an owner for
  /// org.freedesktop.secrets; otherwise secrets live in the user-only file store.
  static Future<bool>? _keyring;
  static Future<bool> _keyringUsable() => _keyring ??= () async {
        if (hostOs != 'linux') return true;
        try {
          final r = await Process.run('dbus-send', [
            '--session', '--print-reply', '--dest=org.freedesktop.DBus', '/org/freedesktop/DBus',
            'org.freedesktop.DBus.NameHasOwner', 'string:org.freedesktop.secrets',
          ]).timeout(const Duration(seconds: 3));
          return r.exitCode == 0 && '${r.stdout}'.contains('boolean true');
        } catch (_) {
          return false;
        }
      }();

  @override
  Future<String?> read(String key) async {
    if (!await _keyringUsable()) return DesktopFileSecrets.read(key);
    try {
      final v = await _s.read(key: key);
      if (v != null || !isDesktop) return v;
    } catch (_) {
      if (!isDesktop) return null;
    }
    return DesktopFileSecrets.read(key);
  }

  @override
  Future<void> write(String key, String? value) async {
    if (!await _keyringUsable()) return DesktopFileSecrets.write(key, value);
    try {
      if (value == null || value.isEmpty) {
        await _s.delete(key: key);
      } else {
        await _s.write(key: key, value: value);
      }
      if (isDesktop) await DesktopFileSecrets.write(key, null); // the keyring has it now
    } catch (_) {
      // Linux without a Secret Service (no gnome-keyring / KWallet running): keep it in a user-only file instead
      if (!isDesktop) rethrow;
      await DesktopFileSecrets.write(key, value);
    }
  }
}

/// Fallback for desktops without a keyring: `<app support>/secrets/<key>` (mode 600 on Linux).
class DesktopFileSecrets {
  static Future<File> _file(String key) async =>
      File(p.join((await getApplicationSupportDirectory()).path, 'secrets', key.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_')));

  static Future<String?> read(String key) async {
    try {
      final f = await _file(key);
      return f.existsSync() ? f.readAsStringSync() : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> write(String key, String? value) async {
    final f = await _file(key);
    if (value == null || value.isEmpty) {
      if (f.existsSync()) f.deleteSync();
      return;
    }
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(value, flush: true);
    if (Platform.isLinux) await Process.run('chmod', ['600', f.path]);
  }
}

class MemorySecretStore implements SecretStore {
  final Map<String, String> data = {};
  @override
  Future<String?> read(String key) async => data[key];
  @override
  Future<void> write(String key, String? value) async {
    if (value == null || value.isEmpty) {
      data.remove(key);
    } else {
      data[key] = value;
    }
  }
}

/// App settings. Base URL and preferences in SharedPreferences; the access token in secure storage.
class SettingsStore extends ChangeNotifier implements ApiConfig {
  SettingsStore(this._prefs, this._secrets);

  final SharedPreferences _prefs;
  final SecretStore _secrets;

  static const _kBaseUrl = 'base_url';
  static const _kToken = 'access_token';
  static const _kLiteral = 'want_literal';
  static const _kRegister = 'register';
  static const _kDirection = 'direction';
  static const _kHaptics = 'haptics';
  static const _kRichMotion = 'rich_motion';

  String? _token;

  static Future<SettingsStore> load({SecretStore secrets = const SecureSecretStore()}) async {
    final prefs = await SharedPreferences.getInstance();
    final s = SettingsStore(prefs, secrets);
    s._token = await secrets.read(_kToken);
    return s;
  }

  @override
  String get baseUrl => _prefs.getString(_kBaseUrl) ?? '';
  @override
  String? get token => _token;

  bool get isConfigured => baseUrl.isNotEmpty && (token ?? '').isNotEmpty;

  Future<void> setBaseUrl(String url) async {
    var u = url.trim();
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    await _prefs.setString(_kBaseUrl, u);
    notifyListeners();
  }

  Future<void> setToken(String? t) async {
    _token = (t == null || t.trim().isEmpty) ? null : t.trim();
    await _secrets.write(_kToken, _token);
    notifyListeners();
  }

  bool get wantLiteral => _prefs.getBool(_kLiteral) ?? false;
  Future<void> setWantLiteral(bool v) async {
    await _prefs.setBool(_kLiteral, v);
    notifyListeners();
  }

  String get register => _prefs.getString(_kRegister) ?? 'formal';
  Future<void> setRegister(String v) async {
    await _prefs.setString(_kRegister, v);
    notifyListeners();
  }

  String get direction => _prefs.getString(_kDirection) ?? 'auto';
  Future<void> setDirection(String v) async {
    await _prefs.setString(_kDirection, v);
    notifyListeners();
  }

  bool get haptics => _prefs.getBool(_kHaptics) ?? true;
  Future<void> setHaptics(bool v) async {
    await _prefs.setBool(_kHaptics, v);
    notifyListeners();
  }

  /// Rich background animations (can be turned off to save battery).
  /// Opening animation: 'full' (≈2.8 s), 'short' (≈1.5 s) or 'off'.
  String get introMode => _prefs.getString('intro_mode') ?? 'full';
  Future<void> setIntroMode(String v) async {
    await _prefs.setString('intro_mode', v);
    notifyListeners();
  }

  /// Whoosh/slash sound during the opening (off by default).
  bool get introSound => _prefs.getBool('intro_sound') ?? false;
  Future<void> setIntroSound(bool v) async {
    await _prefs.setBool('intro_sound', v);
    notifyListeners();
  }

  /// Dictionary: show the English JMdict glosses next to the Persian ones (English always shows when a word
  /// has no Persian yet).
  bool get dictShowEnglish => _prefs.getBool('dict_show_english') ?? true;
  Future<void> setDictShowEnglish(bool v) async {
    await _prefs.setBool('dict_show_english', v);
    notifyListeners();
  }

  bool get richMotion => _prefs.getBool(_kRichMotion) ?? true;
  Future<void> setRichMotion(bool v) async {
    await _prefs.setBool(_kRichMotion, v);
    notifyListeners();
  }

  // Drafts: input is never lost.
  String draft(String screen) => _prefs.getString('draft:$screen') ?? '';
  Future<void> saveDraft(String screen, String text) => _prefs.setString('draft:$screen', text);
}
