// Tesla direkt vom Handy: Anmeldung, Ladehistorie und Rechnungen ohne Ladecockpit-Server
// (für den Modus „Nur Handy“, siehe phone_client.dart).
//
// Wie der Server (app/tesla.py) liest dieser Teil nur: Es gibt hier keinen Code, der Befehle ans Auto
// schickt oder es weckt. Abgerufen wird nur die Supercharger-Ladehistorie.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

const teslaAuthorizeUrl = 'https://auth.tesla.com/oauth2/v3/authorize';
/// Entwickler-Apps mit Client Secret tauschen den Code hier.
const teslaTokenUrl = 'https://fleet-auth.prd.vn.cloud.tesla.com/oauth2/v3/token';
/// Tesla-„Open Source Apps“ ohne Secret melden sich hier mit PKCE an.
const teslaTokenUrlOpenSource = 'https://auth.tesla.com/oauth2/v3/token';
const teslaFleetBase = {
  'eu': 'https://fleet-api.prd.eu.vn.cloud.tesla.com',
  'na': 'https://fleet-api.prd.na.vn.cloud.tesla.com',
};
/// Dieselben Rechte wie der Server: Anmeldung, Refresh-Token und die Ladehistorie samt Rechnungen.
/// Tesla fasst Ladehistorie und Ladebefehle im selben Scope zusammen; gelesen wird nur.
const teslaScopes = 'openid offline_access vehicle_charging_cmds';
/// Diese Adresse steht schon in den meisten Developer-Apps, die mit Ladecockpit laufen.
const defaultTeslaRedirect = 'http://localhost:8077/auth/callback';
const _historyPath = '/api/1/dx/charging/history';

class TeslaDirectException implements Exception {
  TeslaDirectException(this.message, {this.status});
  final String message;
  final int? status;
  @override
  String toString() => message;
}

/// Zufälliger PKCE-Code-Verifier (43–128 Zeichen aus dem erlaubten Alphabet).
String newCodeVerifier([Random? random]) {
  final rnd = random ?? Random.secure();
  final bytes = List<int>.generate(48, (_) => rnd.nextInt(256));
  return base64UrlEncode(bytes).replaceAll('=', '');
}

/// Die S256-Code-Challenge zu einem Verifier (wie pkce_challenge im Server).
String codeChallenge(String verifier) =>
    base64UrlEncode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', '');

String teslaAuthorizeUri({
  required String clientId,
  required String redirectUri,
  required String state,
  required String verifier,
  String locale = 'de-DE',
}) {
  return Uri.parse(teslaAuthorizeUrl).replace(queryParameters: {
    'response_type': 'code',
    'client_id': clientId,
    'redirect_uri': redirectUri,
    'scope': teslaScopes,
    'state': state,
    'locale': locale,
    'prompt': 'login',
    'code_challenge': codeChallenge(verifier),
    'code_challenge_method': 'S256',
  }).toString();
}

/// Den Code aus der Adresse holen, auf die Tesla nach der Anmeldung weiterleitet.
/// Wirft, wenn Tesla einen Fehler meldet oder der state nicht passt.
String codeFromRedirect(String redirected, String expectedState) {
  final uri = Uri.tryParse(redirected.trim());
  if (uri == null || (uri.queryParameters.isEmpty && !redirected.contains('code='))) {
    throw TeslaDirectException('Das ist keine Adresse mit Anmelde-Code.');
  }
  final error = uri.queryParameters['error'];
  if (error != null) {
    final detail = uri.queryParameters['error_description'];
    throw TeslaDirectException('Tesla meldet: $error${detail == null ? '' : ' – $detail'}');
  }
  final code = uri.queryParameters['code'];
  if (code == null || code.isEmpty) {
    throw TeslaDirectException('In der Adresse steht kein Anmelde-Code.');
  }
  if (uri.queryParameters['state'] != expectedState) {
    throw TeslaDirectException('Die Adresse gehört nicht zu dieser Anmeldung. Bitte neu anmelden.');
  }
  return code;
}

/// Wahr, wenn die Weiterleitung auf dieses Gerät zeigt; dann kann die App sie selbst annehmen.
bool isLoopbackRedirect(String redirectUri) {
  final uri = Uri.tryParse(redirectUri);
  if (uri == null || uri.scheme != 'http') return false;
  return uri.host == 'localhost' || uri.host == '127.0.0.1';
}

/// Eine Ladung, wie der Test sie anzeigt.
class DirectCharge {
  DirectCharge({this.start, this.site, this.kwh, this.cost, this.currency, this.invoices = 0});
  final DateTime? start;
  final String? site;
  final double? kwh;
  final double? cost;
  final String? currency;
  final int invoices;
}

double? _num(dynamic value) => value is num ? value.toDouble() : double.tryParse('${value ?? ''}');

/// Ein Eintrag der Tesla-Ladehistorie, vereinfacht (vgl. parse_session im Server).
DirectCharge parseDirectCharge(Map<String, dynamic> raw) {
  var kwh = 0.0;
  var cost = 0.0;
  String? currency;
  for (final fee in (raw['fees'] as List? ?? const [])) {
    if (fee is! Map) continue;
    currency ??= fee['currencyCode']?.toString();
    final total = _num(fee['totalDue']) ?? _num(fee['netDue']) ?? 0.0;
    cost += total;
    if ('${fee['feeType']}'.toUpperCase() == 'CHARGING' &&
        '${fee['uom'] ?? 'kwh'}'.toLowerCase() == 'kwh') {
      for (final k in ['usageBase', 'usageTier1', 'usageTier2', 'usageTier3', 'usageTier4']) {
        kwh += _num(fee[k]) ?? 0.0;
      }
    }
  }
  return DirectCharge(
    start: DateTime.tryParse('${raw['chargeStartDateTime'] ?? ''}')?.toLocal(),
    site: raw['siteLocationName']?.toString(),
    kwh: kwh > 0 ? kwh : null,
    cost: cost > 0 ? cost : null,
    currency: currency,
    invoices: (raw['invoices'] as List? ?? const []).length,
  );
}

/// Ergebnis eines Abrufs der Ladehistorie.
class DirectHistory {
  DirectHistory({required this.charges, required this.total, required this.requests});
  final List<DirectCharge> charges;
  /// Was Tesla als Gesamtzahl meldet; null, wenn Tesla keine nennt.
  final int? total;
  /// So viele bezahlte Abrufe hat das gekostet.
  final int requests;
}

class TeslaDirectClient {
  TeslaDirectClient({http.Client? httpClient, FlutterSecureStorage storage = const FlutterSecureStorage()})
      : _http = httpClient ?? http.Client(),
        _storage = storage;

  final http.Client _http;
  final FlutterSecureStorage _storage;

  static const _prefix = 'tesla_direct_';
  static const clientIdKey = '${_prefix}client_id';
  static const secretKey = '${_prefix}client_secret';
  static const regionKey = '${_prefix}region';
  static const redirectKey = '${_prefix}redirect';
  static const _accessKey = '${_prefix}access';
  static const _refreshKey = '${_prefix}refresh';
  static const _expiresKey = '${_prefix}expires';

  Future<String> read(String key, [String fallback = '']) async => await _storage.read(key: key) ?? fallback;
  Future<void> write(String key, String value) => _storage.write(key: key, value: value.trim());

  Future<bool> get signedIn async => (await _storage.read(key: _refreshKey) ?? '').isNotEmpty;

  Future<void> signOut() async {
    for (final key in [_accessKey, _refreshKey, _expiresKey]) {
      await _storage.delete(key: key);
    }
  }

  Future<String> _tokenUrl() async => (await read(secretKey)).isEmpty ? teslaTokenUrlOpenSource : teslaTokenUrl;

  Future<String> _fleetBase() async => teslaFleetBase[await read(regionKey, 'eu')] ?? teslaFleetBase['eu']!;

  Future<void> exchangeCode(String code, String verifier) async {
    final secret = await read(secretKey);
    final body = {
      'grant_type': 'authorization_code',
      'client_id': await read(clientIdKey),
      'code': code,
      'audience': await _fleetBase(),
      'redirect_uri': await read(redirectKey, defaultTeslaRedirect),
      'code_verifier': verifier,
      if (secret.isNotEmpty) 'client_secret': secret,
    };
    final r = await _http.post(Uri.parse(await _tokenUrl()), body: body).timeout(const Duration(seconds: 30));
    if (r.statusCode != 200) {
      throw TeslaDirectException('Anmeldung bei Tesla fehlgeschlagen (HTTP ${r.statusCode}): ${_short(r.body)}',
          status: r.statusCode);
    }
    await _storeTokens(r.body);
  }

  Future<void> _storeTokens(String body) async {
    final tok = jsonDecode(body);
    if (tok is! Map || tok['access_token'] == null) {
      throw TeslaDirectException('Tesla hat kein Zugriffstoken geschickt.');
    }
    await _storage.write(key: _accessKey, value: '${tok['access_token']}');
    // Tesla-Refresh-Tokens gelten nur einmal – immer den neuesten behalten.
    if (tok['refresh_token'] != null) await _storage.write(key: _refreshKey, value: '${tok['refresh_token']}');
    final expiresIn = (tok['expires_in'] is num) ? (tok['expires_in'] as num).toInt() : 28800;
    final expires = DateTime.now().add(Duration(seconds: expiresIn - 120)).millisecondsSinceEpoch;
    await _storage.write(key: _expiresKey, value: '$expires');
  }

  Future<String> _accessToken({bool forceRefresh = false}) async {
    final token = await _storage.read(key: _accessKey);
    final expires = int.tryParse(await _storage.read(key: _expiresKey) ?? '') ?? 0;
    if (!forceRefresh && token != null && DateTime.now().millisecondsSinceEpoch < expires) return token;
    final refresh = await _storage.read(key: _refreshKey);
    if (refresh == null || refresh.isEmpty) throw TeslaDirectException('Nicht bei Tesla angemeldet.');
    final secret = await read(secretKey);
    final r = await _http.post(Uri.parse(await _tokenUrl()), body: {
      'grant_type': 'refresh_token',
      'client_id': await read(clientIdKey),
      'refresh_token': refresh,
      if (secret.isNotEmpty) 'client_secret': secret,
    }).timeout(const Duration(seconds: 30));
    if (r.statusCode != 200) {
      throw TeslaDirectException('Token-Erneuerung fehlgeschlagen (HTTP ${r.statusCode}). Bitte neu anmelden.',
          status: r.statusCode);
    }
    await _storeTokens(r.body);
    return await _storage.read(key: _accessKey) ?? '';
  }

  Future<dynamic> _get(String path, Map<String, String> params) async {
    final uri = Uri.parse(await _fleetBase() + path).replace(queryParameters: params);
    for (final attempt in [1, 2]) {
      final token = await _accessToken(forceRefresh: attempt == 2);
      final r = await _http.get(uri, headers: {'Authorization': 'Bearer $token'}).timeout(const Duration(seconds: 30));
      if (r.statusCode == 401 && attempt == 1) continue;
      if (r.statusCode >= 400) {
        throw TeslaDirectException('Tesla $path: HTTP ${r.statusCode} – ${_short(r.body)}', status: r.statusCode);
      }
      return jsonDecode(r.body);
    }
    throw TeslaDirectException('Tesla hat die Anmeldung abgelehnt.', status: 401);
  }

  /// Rohdaten von Tesla holen (für den Modus „Nur Handy“). [onRequest] zählt jede bezahlte Anfrage.
  Future<dynamic> _getRaw(String path, Map<String, String> params, {bool bytes = false,
      void Function()? onRequest}) async {
    final uri = Uri.parse(await _fleetBase() + path).replace(queryParameters: params.isEmpty ? null : params);
    for (final attempt in [1, 2]) {
      final token = await _accessToken(forceRefresh: attempt == 2);
      final r = await _http.get(uri, headers: {'Authorization': 'Bearer $token'}).timeout(const Duration(seconds: 60));
      onRequest?.call();
      if (r.statusCode == 401 && attempt == 1) continue;
      if (r.statusCode >= 400) {
        throw TeslaDirectException('Tesla $path: HTTP ${r.statusCode} – ${_short(r.body)}', status: r.statusCode);
      }
      return bytes ? r.bodyBytes : jsonDecode(r.body);
    }
    throw TeslaDirectException('Tesla hat die Anmeldung abgelehnt.', status: 401);
  }

  /// Die ganze Supercharger-Ladehistorie als Rohdaten, Seite für Seite (wie charging_history im Server).
  /// Mit [since] nur Ladungen ab diesem Zeitpunkt.
  Future<List<Map<String, dynamic>>> fullHistory({DateTime? since, void Function()? onRequest}) async {
    final base = <String, String>{'pageSize': '50'};
    if (since != null) base['startTime'] = '${since.toUtc().toIso8601String().split('.').first}Z';
    final items = <Map<String, dynamic>>[];
    final seen = <String>{};
    int? total;
    for (var page = 0; page <= 20; page++) {
      final params = {...base, if (page > 0) 'pageNo': '$page'};
      dynamic body;
      try {
        body = await _getRaw(_historyPath, params, onRequest: onRequest);
      } on TeslaDirectException catch (e) {
        // Lehnt Tesla den Zeitfilter ab, einmal ohne ihn.
        if (page == 0 && since != null && e.status == 400) {
          base.remove('startTime');
          body = await _getRaw(_historyPath, {...base}, onRequest: onRequest);
        } else {
          rethrow;
        }
      }
      final payload = body is Map ? (body['response'] ?? body) : body;
      List pageItems = const [];
      if (payload is List) {
        pageItems = payload;
      } else if (payload is Map) {
        pageItems = (payload['data'] as List?) ?? const [];
        total ??= (payload['totalResults'] as num?)?.toInt();
      }
      var fresh = 0;
      for (final item in pageItems) {
        if (item is! Map) continue;
        final raw = item.cast<String, dynamic>();
        final id = '${raw['sessionId'] ?? raw['session_id'] ?? raw['id'] ?? ''}';
        if (id.isEmpty || !seen.add(id)) continue;
        items.add(raw);
        fresh++;
      }
      // Seiten zählt Tesla mal ab 0, mal ab 1: Doppelte fallen weg, eine kurze Seite beendet die Schleife.
      if (pageItems.length < 50 || (total != null && items.length >= total)) break;
      if (fresh == 0 && page > 1) break;
    }
    return items;
  }

  /// Eine Rechnung als PDF.
  Future<List<int>> invoicePdf(String contentId, {void Function()? onRequest}) async =>
      await _getRaw('/api/1/dx/charging/invoice/${Uri.encodeComponent(contentId)}', const {},
          bytes: true, onRequest: onRequest) as List<int>;

  /// Die erste Seite der Supercharger-Ladehistorie (bis zu 50 Ladungen) – genug für den Test.
  Future<DirectHistory> chargingHistory() async {
    final body = await _get(_historyPath, {'pageSize': '50'});
    final payload = body is Map ? (body['response'] ?? body) : body;
    List items = const [];
    int? total;
    if (payload is List) {
      items = payload;
    } else if (payload is Map) {
      items = (payload['data'] as List?) ?? const [];
      total = (payload['totalResults'] as num?)?.toInt();
    }
    final charges = [
      for (final item in items)
        if (item is Map) parseDirectCharge(item.cast<String, dynamic>()),
    ]..sort((a, b) => (b.start ?? DateTime(0)).compareTo(a.start ?? DateTime(0)));
    return DirectHistory(charges: charges, total: total, requests: 1);
  }
}

String _short(String text) => text.length > 300 ? '${text.substring(0, 300)}…' : text;

/// Nimmt die Weiterleitung von Tesla auf `http://localhost:PORT/…` direkt in der App an.
/// Der Browser des Handys ruft nach der Anmeldung diese Adresse auf; die App lauscht dort kurz.
class LoopbackReceiver {
  HttpServer? _server;

  /// Wartet auf den Aufruf und liefert die vollständige Adresse samt Code.
  Future<String> listen(String redirectUri, {Duration timeout = const Duration(minutes: 10)}) async {
    await close();
    final uri = Uri.parse(redirectUri);
    final port = uri.hasPort ? uri.port : 80;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port, shared: true);
    _server = server;
    final completer = Completer<String>();
    server.listen((request) async {
      final params = request.uri.queryParameters;
      if (request.uri.path != uri.path || (!params.containsKey('code') && !params.containsKey('error'))) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      request.response.headers.contentType = ContentType.html;
      request.response.write('<!doctype html><meta charset="utf-8">'
          '<meta name="viewport" content="width=device-width,initial-scale=1">'
          '<body style="font-family:sans-serif;padding:2em;background:#05090F;color:#E8EEF5">'
          '<h2>Ladecockpit</h2><p>Anmeldung angekommen. Du kannst zur App zurückwechseln.</p>'
          '<p>Sign-in received. You can switch back to the app.</p></body>');
      await request.response.close();
      if (!completer.isCompleted) {
        completer.complete(Uri(
          scheme: 'http',
          host: uri.host,
          port: port,
          path: request.uri.path,
          queryParameters: params,
        ).toString());
      }
    });
    try {
      return await completer.future.timeout(timeout);
    } finally {
      await close();
    }
  }

  Future<void> close() async {
    final server = _server;
    _server = null;
    await server?.close(force: true);
  }
}
