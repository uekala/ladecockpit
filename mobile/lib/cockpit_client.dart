// Verbindung zum Ladecockpit-Server: Anfragen, Antworten und verständliche Fehlertexte.
// Aus main.dart herausgelöst, damit die Oberfläche und die Server-Anbindung getrennt bleiben.
// Die Texte werden zur Laufzeit nachgeschlagen (tr) – wie in main.dart gelten dieselben Ausnahmen.
// ignore_for_file: prefer_const_constructors, prefer_const_literals_to_create_immutables, prefer_const_declarations, unnecessary_brace_in_string_interps

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'document_response.dart';
import 'l10n.dart';

class CockpitClient {
  static const _storage = FlutterSecureStorage();
  static const _urlKey = 'server_url';
  static const _secondUrlKey = 'server_url_second';
  static const _passwordKey = 'app_password';

  CockpitClient({
    http.Client? httpClient,
    Future<String?> Function()? serverUrlProvider,
    Future<String?> Function()? secondUrlProvider,
    Future<String?> Function()? passwordProvider,
    Future<NetworkSnapshot?> Function()? networkProvider,
  })  : _http = httpClient ?? http.Client(),
        _serverUrlProvider = serverUrlProvider,
        _secondUrlProvider = secondUrlProvider,
        _passwordProvider = passwordProvider,
        _networkProvider = networkProvider ?? NetworkSnapshot.current;

  final http.Client _http;
  final Future<String?> Function()? _serverUrlProvider;
  final Future<String?> Function()? _secondUrlProvider;
  /// Die Adresse, über die der Server zuletzt geantwortet hat.
  String? _activeUrl;
  final Future<String?> Function()? _passwordProvider;
  final Future<NetworkSnapshot?> Function() _networkProvider;

  Future<String?> get serverUrl =>
      _serverUrlProvider?.call() ?? _storage.read(key: _urlKey);
  /// Zweite Adresse, etwa die aus dem Heimnetz neben der Tailscale-Adresse.
  /// Wer die erste Adresse vorgibt (Tests), gibt auch die zweite vor.
  Future<String?> get secondServerUrl => _secondUrlProvider != null
      ? _secondUrlProvider()
      : _serverUrlProvider != null
          ? Future.value(null)
          : _storage.read(key: _secondUrlKey);
  Future<String?> get password =>
      _passwordProvider?.call() ?? _storage.read(key: _passwordKey);

  /// Hinweis zu Tailscale und Heimnetz für eine Zeitüberschreitung oder einen
  /// unerreichbaren Server; null bei anderen Fehlern.
  Future<String?> connectionHintFor(Object error) async {
    if (error is! TimeoutException && error is! SocketException) return null;
    final urls = await _configuredUrls();
    final network = await _networkProvider();
    for (final url in urls) {
      // Mit zwei Adressen ist der Rat „Tailscale-Adresse eintragen“ für die
      // Heimnetz-Adresse überflüssig; es zählt nur, ob Tailscale an ist.
      if (urls.length > 1 && _isHome(url)) continue;
      final hint = connectionHint(url, network);
      if (hint != null) return hint;
    }
    return null;
  }

  /// Die Adresse, über die der Server zuletzt erreichbar war.
  String? get activeServerUrl => _activeUrl;

  Future<void> saveConnection(String url, String password, {String secondUrl = ''}) async {
    await _storage.write(key: _urlKey, value: _clean(url));
    await _storage.write(key: _secondUrlKey, value: _clean(secondUrl));
    await _storage.write(key: _passwordKey, value: password);
    _activeUrl = null;
  }

  static String _clean(String url) => url.trim().replaceAll(RegExp(r'/+$'), '');

  static bool _isHome(String url) {
    final host = Uri.tryParse(url)?.host ?? '';
    return host.isNotEmpty && serverNetworkOf(host) == ServerNetwork.home;
  }

  Future<List<String>> _configuredUrls() async {
    final urls = <String>[];
    for (final url in [await serverUrl, await secondServerUrl]) {
      final clean = url == null ? '' : _clean(url);
      if (clean.isNotEmpty && !urls.contains(clean)) urls.add(clean);
    }
    return urls;
  }

  /// Reihenfolge, in der die Adressen versucht werden: im WLAN zuerst die aus
  /// dem Heimnetz, über mobile Daten zuerst die andere (Tailscale), sonst die,
  /// die zuletzt funktioniert hat.
  Future<List<String>> _urlsInOrder() async {
    final urls = await _configuredUrls();
    if (urls.length < 2) return urls;
    final network = await _networkProvider();
    // Ist keine Adresse sichtbar eine aus dem Heimnetz (etwa ein Name wie
    // ladecockpit.fritz.box), gilt die als intern eingetragene zweite.
    final internal = await secondServerUrl;
    final bool Function(String) home = urls.any(_isHome)
        ? _isHome
        : (url) => internal != null && url == _clean(internal);
    bool Function(String)? first;
    if (network != null && network.wifi) {
      first = home;
    } else if (network != null && network.mobileData) {
      first = (url) => !home(url);
    } else if (_activeUrl != null && urls.contains(_activeUrl)) {
      first = (url) => url == _activeUrl;
    }
    if (first == null) return urls;
    return [...urls.where(first), ...urls.where((url) => !first!(url))];
  }

  /// Die Adressen für den Abruf im Hintergrund, die aus dem Heimnetz zuerst.
  Future<List<String>> noticeUrls() async {
    final urls = <String>{
      for (final url in [await secondServerUrl, await serverUrl])
        if (url != null && _clean(url).isNotEmpty) _clean(url),
    };
    return [
      for (final url in urls)
        if (Uri.tryParse(url) case final uri? when uri.scheme == 'https' ||
            (uri.scheme == 'http' && allowsCleartextHttp(uri.host)))
          url,
    ];
  }

  /// Schaltet die Mitteilungen dieses Handys am Server ein oder aus. Beim Einschalten kommen der Schlüssel
  /// (`token`) und der Stand (`after`) für den Abruf im Hintergrund zurück.
  Future<Map<String, dynamic>> switchNotices(String phone, bool enabled) async {
    final uri = await _endpoint('/api/notices');
    final response = await _http.put(uri,
        headers: {...await _headers(json: true), 'Content-Type': 'application/json'},
        body: jsonEncode({'phone': phone, 'enabled': enabled}))
        .timeout(Duration(seconds: 30));
    if (response.statusCode == 401) {
      throw CockpitException(tr('Anmeldung fehlgeschlagen. Bitte App-Passwort prüfen.'));
    }
    if (response.statusCode != 200) {
      throw CockpitException(trf('Benachrichtigungen konnten nicht umgestellt werden (HTTP {0}).', [response.statusCode]));
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
    return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
  }

  Future<Map<String, String>> _headers({bool json = false}) async {
    return cockpitRequestHeaders(await password, json: json);
  }

  /// Kopfzeilen für Anfragen, die die Oberfläche selbst stellt (z. B. Seitenbilder der Rechnungs-PDFs).
  Future<Map<String, String>> requestHeaders() => _headers();

  /// Unverschlüsseltes HTTP ist nur zu Adressen erlaubt, die nicht über das
  /// offene Internet laufen: Tailscale (100.64.0.0/10, *.ts.net,
  /// fd7a:115c:a1e0::/48), private Heimnetze (10/8, 172.16/12, 192.168/16,
  /// fc00::/7), das Gerät selbst und lokale Namen (.local, .home.arpa,
  /// .internal und Namen ohne Punkt). Alles andere braucht HTTPS.
  static bool allowsCleartextHttp(String host) {
    var name = host.toLowerCase();
    if (name.startsWith('[') && name.endsWith(']')) {
      name = name.substring(1, name.length - 1);
    }
    if (name.endsWith('.')) {
      name = name.substring(0, name.length - 1);
    }
    if (name.isEmpty) return false;
    final address = InternetAddress.tryParse(name);
    if (address != null) return _isPrivateAddress(address);
    if (name == 'localhost' || !name.contains('.')) return true;
    return ['.ts.net', '.local', '.home.arpa', '.internal'].any(name.endsWith);
  }

  static bool _isPrivateAddress(InternetAddress address) {
    if (address.isLoopback) return true;
    final b = address.rawAddress;
    if (address.type == InternetAddressType.IPv4) {
      return b[0] == 10 ||
          (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
          (b[0] == 192 && b[1] == 168) ||
          (b[0] == 100 && b[1] >= 64 && b[1] <= 127);
    }
    if (address.type == InternetAddressType.IPv6) {
      return (b[0] & 0xfe) == 0xfc;
    }
    return false;
  }

  Future<Uri> _endpoint(String path) async {
    final urls = await _configuredUrls();
    final base = _activeUrl != null && urls.contains(_activeUrl) ? _activeUrl
        : urls.isEmpty ? null : urls.first;
    return _resolve(base, path);
  }

  Uri _resolve(String? base, String path) {
    if (base == null || base.isEmpty) {
      throw CockpitException(tr('Bitte zuerst die Serveradresse einrichten.'));
    }
    final root = Uri.tryParse(base);
    if (root == null || !root.hasScheme || root.host.isEmpty ||
        (root.scheme != 'http' && root.scheme != 'https')) {
      throw CockpitException(tr('Bitte eine gültige HTTP- oder HTTPS-Serveradresse eingeben.'));
    }
    if (root.scheme == 'http' && !allowsCleartextHttp(root.host)) {
      throw CockpitException(
        tr('Unverschlüsseltes HTTP ist aus Sicherheitsgründen nur im eigenen Netz erlaubt (Tailscale oder Heimnetz). Für andere Adressen bitte HTTPS verwenden.'),
      );
    }
    return root.resolve(path);
  }

  Future<Map<String, dynamic>> invoicePages(String sessionId) async {
    final uri = await _endpoint('/api/invoice/${Uri.encodeComponent(sessionId)}/pages');
    final response = await _http.get(uri, headers: await _headers(json: true))
        .timeout(Duration(seconds: 30));
    return parseDocumentPagesResponse(
      response.statusCode,
      response.body,
      documentLabel: tr('die Rechnung'),
      notFoundMessage: tr('Die Rechnung ist auf dem Server noch nicht verfügbar.'),
    );
  }

  Future<Uri> invoicePageUri(String sessionId, int page) =>
      _endpoint('/api/invoice/${Uri.encodeComponent(sessionId)}/page/$page.png');

  /// Die Rechnung einer Ladung als PDF, zum Teilen oder Speichern.
  Future<List<int>> invoicePdf(String sessionId) async {
    final uri = await _endpoint('/api/invoice/${Uri.encodeComponent(sessionId)}');
    final response = await _http.get(uri, headers: await _headers())
        .timeout(Duration(seconds: 60));
    if (response.statusCode == 401) {
      throw CockpitException(tr('Anmeldung fehlgeschlagen. Bitte App-Passwort prüfen.'));
    }
    if (response.statusCode != 200) {
      throw CockpitException(trf('Die Rechnung konnte nicht geladen werden (HTTP {0}).', [response.statusCode]));
    }
    return response.bodyBytes;
  }

  /// Ladekurve einer Ladung (Leistung und Akkustand über die Zeit); null, wenn der Server keine hat.
  Future<Map<String, dynamic>?> chargeCurve(String sessionId) async {
    try {
      final uri = await _endpoint('/api/session/${Uri.encodeComponent(sessionId)}/curve');
      final response = await _http.get(uri, headers: await _headers(json: true))
          .timeout(Duration(seconds: 30));
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;                     // ohne Kurve bleiben die Details, wie sie waren
    }
  }

  /// Betreibernamen, die der Server kennt, zur Auswahl.
  Future<List<String>> knownOperators() async {
    final uri = await _endpoint('/api/operators');
    final response = await _http.get(uri, headers: await _headers(json: true))
        .timeout(Duration(seconds: 30));
    if (response.statusCode != 200) return [];
    final decoded = jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
    final known = decoded is Map ? decoded['known'] : null;
    return known is List ? known.map((name) => name.toString()).toList() : [];
  }

  /// Ordnet einem Standort einen Betreiber zu; ein leerer Name entfernt die Zuordnung.
  Future<void> assignOperator(String site, String operator) async {
    final uri = await _endpoint('/api/operator');
    final response = await _http.put(uri,
        headers: {...await _headers(json: true), 'Content-Type': 'application/json'},
        body: jsonEncode({'site': site, 'operator': operator}))
        .timeout(Duration(seconds: 30));
    if (response.statusCode == 401) {
      throw CockpitException(tr('Anmeldung fehlgeschlagen. Bitte App-Passwort prüfen.'));
    }
    if (response.statusCode == 404) {
      throw CockpitException(tr('Der Server kann noch keine Betreiber zuordnen. Bitte Ladecockpit aktualisieren.'));
    }
    if (response.statusCode != 200) {
      throw CockpitException(trf('Betreiber konnte nicht gespeichert werden (HTTP {0}).', [response.statusCode]));
    }
  }

  /// Speichert das Design (classic oder dynamic) auf dem Server, für Web-App und Handy.
  Future<void> saveLook(String look) async {
    final uri = await _endpoint('/api/look');
    final response = await _http.put(uri,
        headers: {...await _headers(json: true), 'Content-Type': 'application/json'},
        body: jsonEncode({'look': look}))
        .timeout(Duration(seconds: 30));
    if (response.statusCode == 401) {
      throw CockpitException(tr('Anmeldung fehlgeschlagen. Bitte App-Passwort prüfen.'));
    }
    if (response.statusCode != 200) {
      throw CockpitException(trf('Design konnte nicht gespeichert werden (HTTP {0}).', [response.statusCode]));
    }
  }

  /// Speichert das Ladefenster (Untergrenze, Ladelimit, optional andere Werte im Winter) auf dem Server.
  /// Die Antwort sagt unter `car`, ob das Ladelimit auch im Auto gesetzt wurde (set, failed, unchanged, off).
  Future<Map<String, dynamic>> saveChargeWindow(Map<String, dynamic> window) async {
    final uri = await _endpoint('/api/charge-window');
    final response = await _http.put(uri,
        headers: {...await _headers(json: true), 'Content-Type': 'application/json'},
        body: jsonEncode(window))
        .timeout(Duration(seconds: 30));
    if (response.statusCode == 401) {
      throw CockpitException(tr('Anmeldung fehlgeschlagen. Bitte App-Passwort prüfen.'));
    }
    if (response.statusCode == 404 || response.statusCode == 405) {
      throw CockpitException(tr('Der Server kann das Ladefenster noch nicht speichern. Bitte Ladecockpit aktualisieren.'));
    }
    if (response.statusCode != 200) {
      throw CockpitException(trf('Ladefenster konnte nicht gespeichert werden (HTTP {0}).', [response.statusCode]));
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
    return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
  }

  /// Neue Tesla-Anmeldung auf dem Server beginnen, z. B. um später dazugekommene Berechtigungen wie
  /// Fahrzeugdaten zu erlauben. Liefert die Tesla-Anmeldeseite und die Weiterleitungsadresse des Servers.
  Future<({Uri url, String redirectUri})> startTeslaLogin() async {
    final uri = await _endpoint('/auth/start');
    final response = await _http.post(uri, headers: await _headers()).timeout(Duration(seconds: 30));
    if (response.statusCode == 401) {
      throw CockpitException(tr('Anmeldung fehlgeschlagen. Bitte App-Passwort prüfen.'));
    }
    if (response.statusCode == 404 || response.statusCode == 405) {
      throw CockpitException(tr('Der Server kann die Tesla-Anmeldung noch nicht aus der App starten. Bitte Ladecockpit aktualisieren.'));
    }
    if (response.statusCode != 200) {
      throw CockpitException(_detail(response) ??
          trf('Tesla-Anmeldung konnte nicht gestartet werden (HTTP {0}).', [response.statusCode]));
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
    final url = decoded is Map ? Uri.tryParse(decoded['url']?.toString() ?? '') : null;
    if (url == null || !url.hasScheme) {
      throw CockpitException(tr('Der Server hat keine Tesla-Anmeldeseite geliefert.'));
    }
    return (url: url, redirectUri: decoded['redirect_uri']?.toString() ?? '');
  }

  /// Schickt die Adresse nach der Tesla-Anmeldung (oder nur den Code) an den Server, der damit die Tokens holt.
  Future<void> finishTeslaLogin(String address) async {
    final uri = await _endpoint('/auth/code');
    final response = await _http.post(uri,
        headers: {...await _headers(json: true), 'Content-Type': 'application/json'},
        body: jsonEncode({'value': address.trim()}))
        .timeout(Duration(seconds: 30));
    if (response.statusCode == 401) {
      throw CockpitException(tr('Anmeldung fehlgeschlagen. Bitte App-Passwort prüfen.'));
    }
    if (response.statusCode != 200) {
      throw CockpitException(_detail(response) ??
          trf('Tesla-Anmeldung fehlgeschlagen (HTTP {0}).', [response.statusCode]));
    }
  }

  /// Die Fehlermeldung des Servers (FastAPI: {"detail": "…"}), falls es eine gibt.
  String? _detail(http.Response response) {
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
      final detail = decoded is Map ? decoded['detail'] : null;
      return detail is String && detail.isNotEmpty ? detail : null;
    } catch (_) {
      return null;
    }
  }

  /// Freie Plätze an den Superchargern rund ums Auto abfragen; liefert ok, asleep, scope, wait, off oder failed.
  Future<String> refreshNearby() async {
    final uri = await _endpoint('/api/nearby/refresh');
    final response = await _http.post(uri, headers: await _headers()).timeout(Duration(seconds: 30));
    if (response.statusCode == 401) {
      throw CockpitException(tr('Anmeldung fehlgeschlagen. Bitte App-Passwort prüfen.'));
    }
    if (response.statusCode != 200) {
      throw CockpitException(trf('Abfrage fehlgeschlagen (HTTP {0}).', [response.statusCode]));
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
    return decoded is Map ? (decoded['result']?.toString() ?? 'failed') : 'failed';
  }

  /// Monatsbudget für Ladekosten speichern; `null` schaltet es ab.
  Future<void> saveBudget(double? amount) async {
    final uri = await _endpoint('/api/budget');
    final response = await _http.put(uri,
        headers: {...await _headers(json: true), 'Content-Type': 'application/json'},
        body: jsonEncode({'amount': amount}))
        .timeout(Duration(seconds: 30));
    if (response.statusCode == 401) {
      throw CockpitException(tr('Anmeldung fehlgeschlagen. Bitte App-Passwort prüfen.'));
    }
    if (response.statusCode == 404 || response.statusCode == 405) {
      throw CockpitException(tr('Der Server kann das Budget noch nicht speichern. Bitte Ladecockpit aktualisieren.'));
    }
    if (response.statusCode != 200) {
      throw CockpitException(trf('Budget konnte nicht gespeichert werden (HTTP {0}).', [response.statusCode]));
    }
  }

  /// Reise-Knopf: `start` stellt das Ladelimit im Auto auf 100 %, sonst endet die Reise und das Limit geht
  /// zurück. Die Antwort sagt unter `car`, was daraus wurde (set, unchanged, failed, none).
  Future<Map<String, dynamic>> trip({required bool start}) async {
    final uri = await _endpoint('/api/trip');
    final headers = {...await _headers(json: true), 'Content-Type': 'application/json'};
    final response = await (start ? _http.post(uri, headers: headers) : _http.delete(uri, headers: headers))
        .timeout(Duration(seconds: 60));
    if (response.statusCode == 401) {
      throw CockpitException(tr('Anmeldung fehlgeschlagen. Bitte App-Passwort prüfen.'));
    }
    if (response.statusCode == 404 || response.statusCode == 405) {
      throw CockpitException(tr('Der Server kennt den Reise-Knopf noch nicht. Bitte Ladecockpit aktualisieren.'));
    }
    if (response.statusCode == 409) {
      throw CockpitException(tr('Home Assistant hat keine Ladelimit-Entität der Tesla-Integration.'));
    }
    if (response.statusCode != 200) {
      throw CockpitException(trf('Reise: hat nicht geklappt (HTTP {0}).', [response.statusCode]));
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
    return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
  }

  /// Wächter-Modus je Ort: Einstellung, die Zonen von Home Assistant und wo das Auto gerade steht.
  Future<Map<String, dynamic>> sentryAuto() async {
    final uri = await _endpoint('/api/sentry-auto');
    final response = await _http.get(uri, headers: await _headers(json: true)).timeout(Duration(seconds: 30));
    if (response.statusCode == 401) {
      throw CockpitException(tr('Anmeldung fehlgeschlagen. Bitte App-Passwort prüfen.'));
    }
    if (response.statusCode != 200) {
      throw CockpitException(trf('Wächter-Einstellung konnte nicht geladen werden (HTTP {0}).', [response.statusCode]));
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
    return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
  }

  /// Speichert, ob der Wächter-Modus je Ort geschaltet wird und in welchen Zonen er aus sein soll.
  /// Die Antwort sagt unter `result`, was daraus wurde (on, off, failed, unchanged, …).
  Future<Map<String, dynamic>> saveSentryAuto(bool on, List<String> zones) async {
    final uri = await _endpoint('/api/sentry-auto');
    final response = await _http.put(uri,
        headers: {...await _headers(json: true), 'Content-Type': 'application/json'},
        body: jsonEncode({'on': on, 'zones': zones}))
        .timeout(Duration(seconds: 60));
    if (response.statusCode == 401) {
      throw CockpitException(tr('Anmeldung fehlgeschlagen. Bitte App-Passwort prüfen.'));
    }
    if (response.statusCode != 200) {
      throw CockpitException(trf('Wächter-Einstellung konnte nicht gespeichert werden (HTTP {0}).', [response.statusCode]));
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
    return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
  }

  /// Bereiche ein- und ausblenden (costs, auto, stats). Der Server speichert die Wahl für alle Geräte.
  Future<Map<String, dynamic>> saveAreas(Map<String, bool> areas) async {
    final uri = await _endpoint('/api/areas');
    final response = await _http.put(uri,
        headers: {...await _headers(json: true), 'Content-Type': 'application/json'},
        body: jsonEncode(areas))
        .timeout(Duration(seconds: 30));
    if (response.statusCode == 401) {
      throw CockpitException(tr('Anmeldung fehlgeschlagen. Bitte App-Passwort prüfen.'));
    }
    if (response.statusCode == 404 || response.statusCode == 405) {
      throw CockpitException(tr('Der Server kennt die Bereiche noch nicht. Bitte Ladecockpit aktualisieren.'));
    }
    if (response.statusCode != 200) {
      throw CockpitException(trf('Bereiche konnten nicht gespeichert werden (HTTP {0}).', [response.statusCode]));
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
    return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
  }

  /// Blendet einen Tipp der Einrichtungsprüfung aus; ohne ID erscheint jeder ausgeblendete Tipp wieder.
  Future<void> hideHint(String? id) async {
    final uri = await _endpoint(id == null ? '/api/hints/hidden' : '/api/hint');
    final headers = {...await _headers(json: true), 'Content-Type': 'application/json'};
    final response = await (id == null
            ? _http.delete(uri, headers: headers)
            : _http.put(uri, headers: headers, body: jsonEncode({'id': id, 'hidden': true})))
        .timeout(Duration(seconds: 30));
    if (response.statusCode == 401) {
      throw CockpitException(tr('Anmeldung fehlgeschlagen. Bitte App-Passwort prüfen.'));
    }
    if (response.statusCode != 200) {
      throw CockpitException(trf('Konnte nicht gespeichert werden (HTTP {0}).', [response.statusCode]));
    }
  }

  /// Fahrtenbuch eines Jahres (`2026`) oder Monats (`2026-11`) als CSV, aus dem Kilometerstand.
  Future<String> logbookCsv(String period) => csvExport(path: '/api/logbook/${Uri.encodeComponent(period)}.csv');

  Future<String> csvExport({String path = '/api/export.csv'}) async {
    final uri = await _endpoint(path);
    final response = await _http.get(uri, headers: await _headers())
        .timeout(Duration(seconds: 60));
    if (response.statusCode == 401) {
      throw CockpitException(tr('Anmeldung fehlgeschlagen. Bitte App-Passwort prüfen.'));
    }
    if (response.statusCode != 200) {
      throw CockpitException(trf('CSV-Export fehlgeschlagen (HTTP {0}).', [response.statusCode]));
    }
    return utf8.decode(response.bodyBytes, allowMalformed: true);
  }

  /// Ladehistorie, Messwerte und Rechnungen in einer Datei (ohne die Tesla-Anmeldung).
  Future<List<int>> backupZip() async {
    final uri = await _endpoint('/api/backup.zip');
    final response = await _http.get(uri, headers: await _headers())
        .timeout(Duration(seconds: 180));
    if (response.statusCode == 401) {
      throw CockpitException(tr('Anmeldung fehlgeschlagen. Bitte App-Passwort prüfen.'));
    }
    if (response.statusCode != 200) {
      throw CockpitException(trf('Datensicherung fehlgeschlagen (HTTP {0}).', [response.statusCode]));
    }
    return response.bodyBytes;
  }

  /// Spielt eine Sicherung ein: Der Server prüft die ZIP-Datei und ersetzt dann seine Ladehistorie.
  /// Liefert die Zahl der Ladungen (`sessions`) und Rechnungen (`invoices`) aus der Sicherung.
  Future<Map<String, dynamic>> restoreBackup(List<int> zip) async {
    final uri = await _endpoint('/api/restore');
    final http.Response response;
    try {
      response = await _http.post(uri,
          headers: {...await _headers(json: true), 'Content-Type': 'application/zip'},
          body: zip)
          .timeout(Duration(minutes: 10));
    } on TimeoutException {
      // Der Server kann schon dabei sein: nicht behaupten, es sei nichts passiert.
      throw CockpitException(tr('Der Server hat nicht rechtzeitig geantwortet. Bitte in den Ladevorgängen prüfen, ob die Sicherung eingespielt wurde.'));
    }
    if (response.statusCode == 401) {
      throw CockpitException(tr('Anmeldung fehlgeschlagen. Bitte App-Passwort prüfen.'));
    }
    if (response.statusCode == 404 || response.statusCode == 405) {
      throw CockpitException(tr('Der Server kann noch keine Sicherung einspielen. Bitte Ladecockpit aktualisieren.'));
    }
    if (response.statusCode == 413) {
      throw CockpitException(tr('Die Sicherung ist zu groß. Es wurde nichts geändert.'));
    }
    if (response.statusCode == 400) {
      // Der Server prüft die Datei, bevor er etwas ersetzt.
      throw CockpitException(utf8.decode(response.bodyBytes, allowMalformed: true).contains('newer Ladecockpit')
          ? tr('Die Sicherung stammt von einem neueren Ladecockpit. Bitte zuerst den Server aktualisieren. Es wurde nichts geändert.')
          : tr('Die Datei ist keine lesbare Ladecockpit-Sicherung. Es wurde nichts geändert.'));
    }
    if (response.statusCode != 200) {
      throw CockpitException(trf('Einspielen fehlgeschlagen (HTTP {0}).', [response.statusCode]));
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
    return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
  }

  Future<List<int>> invoiceZip(String month) async {
    final uri = await _endpoint('/api/invoices/$month.zip');
    final response = await _http.get(uri, headers: await _headers())
        .timeout(Duration(seconds: 120));
    if (response.statusCode == 401) {
      throw CockpitException(tr('Anmeldung fehlgeschlagen. Bitte App-Passwort prüfen.'));
    }
    if (response.statusCode == 404) {
      throw CockpitException(tr('Für diesen Monat sind keine Rechnungen vorhanden.'));
    }
    if (response.statusCode != 200) {
      throw CockpitException(trf('Rechnungs-ZIP fehlgeschlagen (HTTP {0}).', [response.statusCode]));
    }
    return response.bodyBytes;
  }

  Future<Map<String, dynamic>> monthReportPages(String month) async {
    final uri = await _endpoint('/api/report/$month/pages');
    final response = await _http.get(uri, headers: await _headers(json: true))
        .timeout(Duration(seconds: 60));
    return parseDocumentPagesResponse(
      response.statusCode,
      response.body,
      documentLabel: tr('den Monatsbericht'),
    );
  }

  Future<Uri> monthReportPageUri(String month, int page) =>
      _endpoint('/api/report/$month/page/$page.png');

  Future<Map<String, dynamic>> yearReportPages(String year) async {
    final uri = await _endpoint('/api/year/$year/pages');
    final response = await _http.get(uri, headers: await _headers(json: true))
        .timeout(Duration(seconds: 60));
    return parseDocumentPagesResponse(
      response.statusCode,
      response.body,
      documentLabel: tr('die Jahresübersicht'),
    );
  }

  Future<Uri> yearReportPageUri(String year, int page) =>
      _endpoint('/api/year/$year/page/$page.png');

  /// Lädt das Dashboard. Mit zwei Adressen wird die passende zuerst versucht
  /// und bei fehlender Verbindung die andere; die erreichbare gilt danach auch
  /// für Rechnungen, Berichte und Bilder.
  Future<Map<String, dynamic>> dashboard() async {
    final urls = await _urlsInOrder();
    if (urls.isEmpty) _resolve(null, '/api/dashboard');
    final headers = await _headers(json: true);
    Object? lastError;
    for (var i = 0; i < urls.length; i++) {
      final isLast = i == urls.length - 1;
      final uri = _resolve(urls[i], '/api/dashboard');
      try {
        final response = await _http.get(uri, headers: headers)
            .timeout(Duration(seconds: isLast ? 20 : 6));
        final data = parseDashboardResponse(response.statusCode, response.body);
        _activeUrl = urls[i];
        return data;
      } on Object catch (error) {
        final unreachable = error is TimeoutException || error is SocketException ||
            error is HandshakeException || error is http.ClientException;
        if (isLast || !unreachable) rethrow;
        lastError = error;
      }
    }
    throw lastError ?? CockpitException(tr('Bitte zuerst die Serveradresse einrichten.'));
  }
}

Map<String, String> cockpitRequestHeaders(String? password, {bool json = false}) {
  final headers = <String, String>{
    'Accept': json ? 'application/json' : '*/*',
  };
  final secret = password ?? '';
  if (secret.isNotEmpty) {
    headers['Authorization'] =
        'Basic ${base64Encode(utf8.encode('ladecockpit:$secret'))}';
  }
  return headers;
}

Map<String, dynamic> parseDashboardResponse(int statusCode, String body) {
  if (statusCode == 401 || statusCode == 403) {
    throw CockpitException(
      tr('Anmeldung fehlgeschlagen (HTTP 401/403). Bitte App-Passwort und Zugriffsrechte prüfen.'),
    );
  }
  if (statusCode != 200) {
    throw CockpitException(trf('Server antwortet mit HTTP {0}.', [statusCode]));
  }
  final decoded = jsonDecode(body);
  if (decoded is! Map<String, dynamic>) {
    throw CockpitException(tr('Ungültige Antwort vom Ladecockpit.'));
  }
  return decoded;
}

/// [hint] ist ein Hinweis aus [connectionHint]; er steht bei Zeitüberschreitung
/// und unerreichbarem Server unter der Meldung.
String connectionErrorMessage(Object error, {String? hint}) {
if (error is CockpitException) {
  return error.message;
}
String withHint(String message) => hint == null ? message : '$message\n\n$hint';
if (error is TimeoutException) {
  return withHint(tr('Zeitüberschreitung: Der Server hat nicht rechtzeitig geantwortet. Bitte Verbindung prüfen und erneut versuchen.'));
}
if (error is HandshakeException) {
  return tr('Sichere Verbindung fehlgeschlagen: Bitte HTTPS-Zertifikat und Serveradresse prüfen.');
}
if (error is SocketException) {
  final details = <String>[
    error.message,
    if (error.osError != null) error.osError!.message,
    if (error.address != null) trf('Adresse: {0}', [error.address]),
    if (error.port != null) trf('Port: {0}', [error.port]),
  ].where((part) => part.trim().isNotEmpty).toSet().join(' · ');
  return withHint(trf('Server nicht erreichbar: Netzwerk, Serveradresse oder VPN/Tailscale-Verbindung prüfen.\nDiagnose: {0}', [details]));
}
if (error is HttpException) {
  return trf('Netzwerkfehler bei der HTTP-Verbindung: {0}', [error.message]);
}
if (error is FormatException) {
  return tr('Der Server hat eine ungültige Antwort gesendet. Bitte später erneut versuchen.');
}
return trf('Verbindung fehlgeschlagen.\nDiagnose: {0} · {1}', [error.runtimeType, error]);
}

/// Fehlertext für Meldungen: Netzwerkfehler wie beim Laden, sonst ohne „Exception:“-Vorsatz.
String friendlyError(Object error) {
  if (error is CockpitException || error is TimeoutException || error is SocketException ||
      error is HandshakeException || error is HttpException || error is FormatException) {
    return connectionErrorMessage(error);
  }
  final text = error.toString().replaceFirst(RegExp(r'^[A-Za-z]*Exception[:(]?\s*'), '').trim();
  return text.isEmpty ? tr('Das hat nicht geklappt.') : trf('Das hat nicht geklappt: {0}', [text]);
}

/// Was die Netzwerkschnittstellen des Handys über die Verbindung verraten.
/// Braucht keine Berechtigung; erkannt wird nur an den üblichen Namen
/// (Android: wlan0, rmnet…, tun0; iOS: en0, pdp_ip…, utun…).
class NetworkSnapshot {
  const NetworkSnapshot({required this.wifi, required this.mobileData, required this.vpn});

  final bool wifi;
  final bool mobileData;
  final bool vpn;

  static final _wifiNames = RegExp(r'^(wlan|swlan|en0$)');
  static final _mobileNames = RegExp(r'^(rmnet|ccmni|pdp_ip|v4-rmnet|clat|seth_)');
  static final _vpnNames = RegExp(r'^(tun|utun|ppp|wg|ipsec)');

  /// [interfaces]: Name und Adressen je Schnittstelle, ohne Loopback und Link-Local.
  factory NetworkSnapshot.fromInterfaces(Iterable<(String, List<InternetAddress>)> interfaces) {
    var wifi = false, mobileData = false, vpn = false;
    for (final (rawName, addresses) in interfaces) {
      final name = rawName.toLowerCase();
      if (addresses.isEmpty) continue;
      if (_wifiNames.hasMatch(name)) wifi = true;
      if (_mobileNames.hasMatch(name)) mobileData = true;
      // iOS hat immer ein paar utun-Schnittstellen mit IPv6 für eigene Dienste;
      // ein VPN wie Tailscale gibt seiner eine IPv4-Adresse.
      if (_vpnNames.hasMatch(name) &&
          addresses.any((a) => a.type == InternetAddressType.IPv4)) {
        vpn = true;
      }
    }
    return NetworkSnapshot(wifi: wifi, mobileData: mobileData, vpn: vpn);
  }

  /// Der aktuelle Stand des Handys, oder null, wenn das System nichts verrät.
  static Future<NetworkSnapshot?> current() async {
    try {
      final list = await NetworkInterface.list().timeout(const Duration(seconds: 2));
      if (list.isEmpty) return null;
      return NetworkSnapshot.fromInterfaces(
          list.map((i) => (i.name, i.addresses)));
    } catch (_) {
      return null;
    }
  }
}

enum ServerNetwork { tailscale, home, other }

/// Wo die Serveradresse liegt: im Tailscale-Netz, im Heimnetz oder woanders.
ServerNetwork serverNetworkOf(String host) {
  var name = host.toLowerCase();
  if (name.startsWith('[') && name.endsWith(']')) {
    name = name.substring(1, name.length - 1);
  }
  if (name.endsWith('.')) name = name.substring(0, name.length - 1);
  final address = InternetAddress.tryParse(name);
  if (address != null) {
    final b = address.rawAddress;
    if (address.type == InternetAddressType.IPv4 && b[0] == 100 && b[1] >= 64 && b[1] <= 127) {
      return ServerNetwork.tailscale;
    }
    if (address.type == InternetAddressType.IPv6 &&
        b[0] == 0xfd && b[1] == 0x7a && b[2] == 0x11 && b[3] == 0x5c && b[4] == 0xa1 && b[5] == 0xe0) {
      return ServerNetwork.tailscale;
    }
    if (address.isLoopback) return ServerNetwork.other;
  }
  if (name.endsWith('.ts.net')) return ServerNetwork.tailscale;
  return CockpitClient.allowsCleartextHttp(name) ? ServerNetwork.home : ServerNetwork.other;
}

/// Ein Satz, der bei Zeitüberschreitung oder unerreichbarem Server sagt, was
/// wahrscheinlich fehlt: Tailscale ist aus, oder die Adresse aus dem Heimnetz
/// wird über mobile Daten benutzt. Null, wenn nichts davon passt.
String? connectionHint(String? serverUrl, NetworkSnapshot? network) {
  final host = serverUrl == null ? null : Uri.tryParse(serverUrl)?.host;
  if (host == null || host.isEmpty) return null;
  final where = serverNetworkOf(host);
  if (where == ServerNetwork.tailscale && network != null && !network.vpn) {
    return tr('Tailscale ist auf dem Handy offenbar aus. Öffne die Tailscale-App, verbinde dich und tippe dann auf „Erneut versuchen“.');
  }
  if (where == ServerNetwork.home && network != null && network.mobileData && !network.wifi) {
    return trf('Du bist über mobile Daten verbunden. Die Adresse {0} gibt es nur in deinem WLAN zu Hause. Schalte Tailscale ein und trag unter „Verbindung einrichten“ die Tailscale-Adresse deines Servers ein (sie beginnt mit 100.).', [host]);
  }
  if (where == ServerNetwork.home && network == null) {
    return trf('Bist du unterwegs? Die Adresse {0} gibt es nur in deinem WLAN zu Hause. Unterwegs brauchst du Tailscale und die Tailscale-Adresse deines Servers (sie beginnt mit 100.).', [host]);
  }
  return null;
}
