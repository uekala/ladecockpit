import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'app_theme.dart';

/// Merkt sich das Design auf dem Handy, damit beim Start nicht kurz das andere aufblitzt
/// und der Modus „Nur Handy“ ohne Server ein Design hat.
class LookStore {
  LookStore({FlutterSecureStorage storage = const FlutterSecureStorage()}) : _storage = storage;

  static const _key = 'look';
  final FlutterSecureStorage _storage;

  Future<String?> read() async {
    try {
      final value = await _storage.read(key: _key);
      return value == null ? null : normalizeLook(value);
    } catch (_) {
      return null;
    }
  }

  Future<void> write(String look) async {
    try {
      await _storage.write(key: _key, value: normalizeLook(look));
    } catch (_) {
      // Nicht gespeichert: beim nächsten Start gilt wieder, was der Server sagt.
    }
  }
}
