// Mitteilungen, die das Handy selbst beim Server abholt und anzeigt (Android).
// Den Abruf im Hintergrund macht android_notices/Mitteilungen.kt, auch wenn die App zu ist. Er benutzt einen
// eigenen Schlüssel, der beim Server nichts außer Mitteilungen lesen darf; das App-Passwort bleibt, wo es ist.
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'l10n.dart';

class PhoneNotices {
  PhoneNotices({bool? supported, Future<String> Function()? phoneId})
      : supported = supported ??
            (Platform.isAndroid && !Platform.environment.containsKey('FLUTTER_TEST')),
        _phoneId = phoneId ?? _storedPhoneId;

  static const channel = MethodChannel('ladecockpit/mitteilungen');
  static const _storage = FlutterSecureStorage();
  static const _phoneKey = 'notice_phone';

  final bool supported;
  final Future<String> Function() _phoneId;

  /// Zufällige Kennung, an der der Server dieses Handy wiedererkennt.
  Future<String> get phoneId => _phoneId();

  static Future<String> _storedPhoneId() async {
    final saved = await _storage.read(key: _phoneKey);
    if (saved != null && saved.length >= 16) return saved;
    final random = Random.secure();
    final id = [for (var i = 0; i < 16; i++) random.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
    await _storage.write(key: _phoneKey, value: id);
    return id;
  }

  Future<T?> _call<T>(String method, [Map<String, Object?>? arguments]) async {
    if (!supported) return null;
    try {
      return await channel.invokeMethod<T>(method, arguments);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<bool> get isOn async => await _call<bool>('isOn') ?? false;

  /// Fragt bei Android nach der Erlaubnis; ohne Antwort gilt sie als verweigert.
  Future<bool> askPermission() async => await _call<bool>('askPermission') ?? false;

  /// [quiet]: nur Adressen und Schlüssel erneuern, ohne die erste Mitteilung zu zeigen.
  Future<void> turnOn({
    required List<String> urls,
    required String token,
    required int after,
    bool quiet = false,
  }) =>
      _call<void>('turnOn', {
        'urls': urls,
        'token': token,
        'after': after,
        'quiet': quiet,
        'texts': {
          'app': 'Ladecockpit',
          'locked': tr('Neue Mitteilung'),
          'onTitle': tr('Benachrichtigungen sind an'),
          'onText': tr('Ab jetzt meldet sich Ladecockpit hier.'),
          // Jede Art hat einen Kanal und lässt sich in den Einstellungen von Android abschalten.
          'channels': {
            'hints': tr('Hinweise zum Auto und Laden'),
            'invoices': tr('Neue Rechnungen'),
            'reports': tr('Monats- und Jahresbericht'),
            'problems': tr('Verbindung prüfen'),
          },
        },
      });

  Future<void> turnOff() => _call<void>('turnOff');

  Future<void> openSettings() => _call<void>('openSettings');

  /// Ruft [onTarget] mit der Stelle auf, zu der eine angetippte Mitteilung führt, beim Start und im Betrieb.
  Future<void> listen(void Function(String target) onTarget) async {
    if (!supported) return;
    Future<void> take() async {
      final target = await _call<String>('takeTarget');
      if (target != null && target.isNotEmpty) onTarget(target);
    }

    channel.setMethodCallHandler((call) async {
      if (call.method == 'opened') await take();
    });
    await take();
  }
}
