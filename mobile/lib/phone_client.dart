// Modus „Nur Handy“: Ladecockpit ohne Server. Die App holt die Ladehistorie und die Rechnungen selbst
// bei Tesla, speichert sie auf dem Handy und berechnet das Cockpit daraus (phone_dashboard.dart).
// Gelesen wird nur; es gibt keinen Code, der das Auto weckt oder ihm Befehle schickt.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import 'cockpit_client.dart';
import 'document_response.dart';
import 'l10n.dart';
import 'phone_dashboard.dart';
import 'tesla_direct.dart';

/// Welche Art von Ladecockpit die App nutzt: den eigenen Server oder nur das Handy.
class AppMode {
  AppMode({FlutterSecureStorage storage = const FlutterSecureStorage()}) : _storage = storage;
  final FlutterSecureStorage _storage;
  static const _key = 'app_mode';
  static const phone = 'phone';
  static const server = 'server';

  Future<bool> get isPhone async => await _storage.read(key: _key) == phone;
  Future<void> set(String mode) => _storage.write(key: _key, value: mode);
}

/// Ladungen (Rohdaten von Tesla), Abgleichsstand und Rechnungs-PDFs auf dem Handy.
class PhoneStore {
  PhoneStore({Future<Directory> Function()? directory}) : _directory = directory ?? getApplicationDocumentsDirectory;
  final Future<Directory> Function() _directory;

  Future<Directory> _dir() async {
    final dir = Directory('${(await _directory()).path}/nur-handy');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<File> get _file async => File('${(await _dir()).path}/ladungen.json');

  Future<Map<String, dynamic>> read() async {
    final file = await _file;
    if (!await file.exists()) return {'sessions': <String, dynamic>{}, 'meta': <String, dynamic>{}};
    try {
      final data = jsonDecode(await file.readAsString());
      if (data is Map<String, dynamic>) {
        data['sessions'] = (data['sessions'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
        data['meta'] = (data['meta'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
        return data;
      }
    } on FormatException {
      // Eine kaputte Datei: neu anfangen; die Ladungen kommen beim nächsten Abgleich wieder.
    }
    return {'sessions': <String, dynamic>{}, 'meta': <String, dynamic>{}};
  }

  Future<void> write(Map<String, dynamic> data) async {
    final file = await _file;
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(data), flush: true);
    await tmp.rename(file.path);
  }

  Future<File> invoiceFile(String contentId) async {
    final dir = Directory('${(await _dir()).path}/rechnungen');
    if (!await dir.exists()) await dir.create(recursive: true);
    return File('${dir.path}/${contentId.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_')}.pdf');
  }

  /// Alles löschen, was der Modus auf dem Handy gespeichert hat.
  Future<void> clear() async {
    final dir = await _dir();
    if (await dir.exists()) await dir.delete(recursive: true);
  }
}

/// Wie oft die App von sich aus bei Tesla nachfragt. Ein Abruf kostet bei Tesla etwa 0,002 $.
const phoneSyncEvery = Duration(hours: 1);
/// Ein Ziehen zum Aktualisieren fragt höchstens so oft.
const phoneManualSyncEvery = Duration(minutes: 2);

class PhoneCockpitClient extends CockpitClient {
  PhoneCockpitClient({TeslaDirectClient? tesla, PhoneStore? store, DateTime Function()? clock})
      : _tesla = tesla ?? TeslaDirectClient(),
        _store = store ?? PhoneStore(),
        _clock = clock ?? DateTime.now;

  final TeslaDirectClient _tesla;
  final PhoneStore _store;
  final DateTime Function() _clock;

  /// Beim nächsten Laden bei Tesla nachfragen, wenn der letzte Abgleich ein paar Minuten her ist.
  bool wantFresh = false;

  static String _month(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';

  /// Neue Ladungen bei Tesla holen und speichern. Liefert die gespeicherten Daten.
  Future<Map<String, dynamic>> sync({bool force = false}) async {
    final data = await _store.read();
    final meta = data['meta'] as Map<String, dynamic>;
    final sessions = data['sessions'] as Map<String, dynamic>;
    final now = _clock();
    final last = DateTime.tryParse('${meta['last_sync'] ?? ''}');
    final due = last == null ||
        now.difference(last) >= (force ? phoneManualSyncEvery : phoneSyncEvery) ||
        (meta['error'] != null && now.difference(last) >= phoneManualSyncEvery);
    if (!due || !await _tesla.signedIn) return data;
    final month = _month(now.toUtc());
    if (meta['calls_month'] != month) {
      meta['calls_month'] = month;
      meta['calls'] = 0;
    }
    void count() => meta['calls'] = ((meta['calls'] as num?) ?? 0).toInt() + 1;
    try {
      // Nach dem ersten Abgleich nur die letzten 30 Tage: Rechnungen kommen oft Tage später.
      final since = sessions.isEmpty ? null : now.subtract(const Duration(days: 30));
      final items = await _tesla.fullHistory(since: since, onRequest: count);
      for (final raw in items) {
        final id = '${raw['sessionId'] ?? raw['session_id'] ?? raw['id'] ?? ''}';
        if (id.isNotEmpty) sessions[id] = raw;
      }
      meta['last_sync'] = now.toUtc().toIso8601String();
      meta.remove('error');
    } catch (e) {
      meta['last_sync'] = now.toUtc().toIso8601String();
      meta['error'] = '$e';
    }
    await _store.write(data);
    return data;
  }

  @override
  Future<Map<String, dynamic>> dashboard() async {
    final force = wantFresh;
    wantFresh = false;
    final data = await sync(force: force);
    final meta = data['meta'] as Map<String, dynamic>;
    final raws = (data['sessions'] as Map<String, dynamic>).values.whereType<Map>()
        .map((r) => r.cast<String, dynamic>()).toList();
    final signedIn = await _tesla.signedIn;
    final last = DateTime.tryParse('${meta['last_sync'] ?? ''}');
    final calls = meta['calls_month'] == _month(_clock().toUtc()) ? ((meta['calls'] as num?) ?? 0).toInt() : 0;
    return buildPhoneDashboard(
      raws,
      now: _clock(),
      lang: appLanguage,
      setup: {
        'tesla_configured': true,
        'tesla_connected': signedIn,
        'tesla_auth_error': signedIn ? null : tr('Im Modus „Nur Handy“ bei Tesla anmelden (Verbindungseinstellungen).'),
        'ha_configured': false,
        'ha_ok': false,
        'phone_mode': true,
      },
      sync: {
        'last': last?.toIso8601String(),
        'next': last?.add(phoneSyncEvery).toIso8601String(),
        'error': meta['error'],
        'burst': false,
      },
      apiCalls: calls,
    );
  }

  Future<Map<String, dynamic>?> _raw(String sessionId) async {
    final sessions = (await _store.read())['sessions'] as Map<String, dynamic>;
    final raw = sessions[sessionId];
    return raw is Map ? raw.cast<String, dynamic>() : null;
  }

  @override
  Future<List<int>> invoicePdf(String sessionId) async {
    final raw = await _raw(sessionId);
    final ids = [
      for (final inv in (raw?['invoices'] as List? ?? const []).whereType<Map>())
        if (inv['contentId'] != null) '${inv['contentId']}',
    ];
    if (ids.isEmpty) throw CockpitException(tr('Zu dieser Ladung gibt es noch keine Rechnung.'));
    final file = await _store.invoiceFile(ids.first);
    if (await file.exists()) return file.readAsBytes();
    final bytes = await _tesla.invoicePdf(ids.first);
    await file.writeAsBytes(bytes, flush: true);
    return bytes;
  }

  @override
  Future<String> csvExport({String path = '/api/export.csv'}) async {
    if (path != '/api/export.csv') throw _notYet();
    final sessions = (await _store.read())['sessions'] as Map<String, dynamic>;
    return phoneCsv(sessions.values.whereType<Map>().map((r) => r.cast<String, dynamic>()).toList(), lang: appLanguage);
  }

  CockpitException _notYet() => CockpitException(tr('Im Modus „Nur Handy“ noch nicht verfügbar.'));

  @override
  Future<Map<String, dynamic>?> chargeCurve(String sessionId) async => null;
  @override
  Future<void> hideHint(String? id) async {}
  @override
  Future<List<String>> knownOperators() async => throw _notYet();
  @override
  Future<void> assignOperator(String site, String operator) async => throw _notYet();
  @override
  Future<Map<String, dynamic>> saveChargeWindow(Map<String, dynamic> window) async => throw _notYet();
  @override
  Future<void> saveBudget(double? amount) async => throw _notYet();
  @override
  Future<String> refreshNearby() async => throw _notYet();
  @override
  Future<Map<String, dynamic>> sentryAuto() async => throw _notYet();
  @override
  Future<Map<String, dynamic>> saveSentryAuto(bool on, List<String> zones) async => throw _notYet();
  @override
  Future<Map<String, dynamic>> trip({required bool start}) async => throw _notYet();
  @override
  Future<Map<String, dynamic>> invoicePages(String sessionId) async => throw _notYet();
  @override
  Future<List<int>> backupZip() async => throw _notYet();
  @override
  Future<Map<String, dynamic>> restoreBackup(List<int> zip) async => throw _notYet();
  @override
  Future<List<int>> invoiceZip(String month) async => throw _notYet();
  @override
  Future<Map<String, dynamic>> monthReportPages(String month) async => throw _notYet();
  @override
  Future<Map<String, dynamic>> yearReportPages(String year) async => throw _notYet();
  @override
  Future<String?> connectionHintFor(Object error) async => null;
}
