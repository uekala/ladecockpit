import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

/// Version dieses Builds. Release-Builds bekommen sie aus dem Release-Tag
/// (`--dart-define=LADECOCKPIT_VERSION=0.12.8`); Test-Builds haben keine und
/// suchen nie nach Updates.
const appVersion = String.fromEnvironment('LADECOCKPIT_VERSION');

/// Die letzten Releases. Nicht `releases/latest`: Seit dem gemeinsamen Release-Schema
/// tragen App-Releases `mobile-vX.Y.Z` und Dienst-Releases `vX.Y.Z` (ohne APK); das
/// neueste Release ist also nicht unbedingt eines mit APK.
const _releasesUrl = 'https://api.github.com/repos/uekala/ladecockpit/releases?per_page=20';

class UpdateInfo {
  const UpdateInfo({required this.version, required this.downloadUrl, required this.pageUrl});

  final String version;

  /// Direkter Link zur APK.
  final String downloadUrl;
  final String pageUrl;
}

/// Zerlegt "0.12.7", "v0.12.7" oder "mobile-v0.12.7" in Zahlen; null für alles andere.
List<int>? parseVersion(String value) {
  final match = RegExp(r'^(?:mobile-)?v?(\d+)\.(\d+)\.(\d+)$').firstMatch(value.trim());
  if (match == null) return null;
  return [for (var i = 1; i <= 3; i++) int.parse(match.group(i)!)];
}

/// True, wenn [candidate] eine höhere Version als [current] ist.
bool isNewerVersion(String candidate, String current) {
  final a = parseVersion(candidate);
  final b = parseVersion(current);
  if (a == null || b == null) return false;
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i] > b[i];
  }
  return false;
}

/// Fragt GitHub einmal pro App-Start, ob es ein neueres Release gibt.
/// Abgerufen werden nur die öffentlichen Release-Informationen; nichts über den Nutzer,
/// das Auto oder die Ladedaten verlässt das Handy.
class UpdateChecker {
  UpdateChecker({
    http.Client? httpClient,
    FlutterSecureStorage storage = const FlutterSecureStorage(),
    String? currentVersion,
    bool? isAndroid,
  })  : _http = httpClient ?? http.Client(),
        _storage = storage,
        _current = currentVersion ?? appVersion,
        _isAndroid = isAndroid ?? Platform.isAndroid;

  static const _enabledKey = 'update_check';

  final http.Client _http;
  final FlutterSecureStorage _storage;
  final String _current;
  final bool _isAndroid;

  /// Update-Prüfungen ergeben nur für Release-Builds auf Android Sinn:
  /// iOS hat keine APK, und Test-Builds tragen keine Version.
  bool get supported => _isAndroid && parseVersion(_current) != null;

  Future<bool> get enabled async => (await _storage.read(key: _enabledKey)) != 'off';

  Future<void> setEnabled(bool value) =>
      _storage.write(key: _enabledKey, value: value ? 'on' : 'off');

  /// Gibt das neuere Release zurück, oder null, wenn es keines gibt, die Prüfung
  /// abgeschaltet oder nicht unterstützt ist oder GitHub nicht erreichbar ist.
  Future<UpdateInfo?> check() async {
    if (!supported || !await enabled) return null;
    try {
      final response = await _http.get(
        Uri.parse(_releasesUrl),
        headers: {'Accept': 'application/vnd.github+json', 'User-Agent': 'Ladecockpit-App'},
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return null;
      return updateFromReleases(jsonDecode(response.body), _current);
    } catch (_) {
      return null;
    }
  }
}

/// Sucht aus GitHubs Release-Liste das neueste Release mit APK heraus, das neuer ist
/// als [currentVersion]. Versteht `vX.Y.Z` (bis 0.59) und `mobile-vX.Y.Z` (Release-Schema).
UpdateInfo? updateFromReleases(dynamic releases, String currentVersion) {
  if (releases is! List) return null;
  UpdateInfo? best;
  for (final release in releases) {
    final update = updateFromRelease(release, currentVersion);
    if (update != null && (best == null || isNewerVersion(update.version, best.version))) {
      best = update;
    }
  }
  return best;
}

/// Prüft ein einzelnes Release: veröffentlicht, neuer als [currentVersion] und mit
/// `ladecockpit-….apk`. Releases ohne APK (Dienst-Releases, oder die APK hängt noch
/// nicht dran) bieten kein Update an.
UpdateInfo? updateFromRelease(dynamic release, String currentVersion) {
  if (release is! Map) return null;
  final tag = release['tag_name'];
  final page = release['html_url'];
  if (tag is! String || page is! String) return null;
  if (release['draft'] == true || release['prerelease'] == true) return null;
  if (!isNewerVersion(tag, currentVersion)) return null;
  final version = parseVersion(tag)!.join('.');
  final assets = release['assets'];
  if (assets is! List) return null;
  for (final asset in assets) {
    if (asset is Map &&
        asset['name'] is String &&
        RegExp(r'^ladecockpit-[0-9.]+\.apk$').hasMatch(asset['name'] as String) &&
        asset['browser_download_url'] is String) {
      return UpdateInfo(
          version: version, downloadUrl: asset['browser_download_url'] as String, pageUrl: page);
    }
  }
  return null;
}
