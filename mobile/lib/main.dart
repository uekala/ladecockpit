// Die Texte werden zur Laufzeit nachgeschlagen (tr), Widgets mit ihnen können also nicht const sein.
// ignore_for_file: prefer_const_constructors, prefer_const_literals_to_create_immutables, prefer_const_declarations, unnecessary_brace_in_string_interps
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
export 'document_response.dart' show CockpitException;
export 'cockpit_client.dart';
import 'cockpit_client.dart';
import 'app_lock.dart';
import 'zoomable.dart';
import 'dashboard_cache.dart';
import 'format.dart';
import 'l10n.dart';
import 'theme/app_theme.dart';
import 'update_check.dart';

void main() {
  // Bis der Server geantwortet hat, spricht die App die Sprache des Handys.
  appLanguage = languageFrom(Platform.localeName) ?? 'en';
  runApp(const LadecockpitApp());
}

/// Wie oft das Cockpit neu geladen wird: so, wie der Server es vorgibt (`status.refresh` in Sekunden),
/// sonst 10 s während das Auto lädt und 30 s ohne Laden.
Duration refreshInterval(Map<String, dynamic>? data) {
  final status = data?['status'];
  if (status is Map) {
    final seconds = status['refresh'];
    if (seconds is num && seconds >= 5) return Duration(seconds: seconds.round());
    if (status['charging'] == true) return const Duration(seconds: 10);
  }
  return const Duration(seconds: 30);
}

class LadecockpitApp extends StatelessWidget {
  const LadecockpitApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: tr('Ladecockpit'),
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark,
      builder: (context, child) => AppLockGate(child: child ?? SizedBox.shrink()),
      home: DashboardPage(),
    );
  }
}

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key, this.client, this.updates, this.cache, this.lock});

  /// Für Tests austauschbar; die App nutzt die Standards.
  final CockpitClient? client;
  final UpdateChecker? updates;
  final DashboardCache? cache;
  final AppLock? lock;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> with WidgetsBindingObserver {
  late final CockpitClient _client = widget.client ?? CockpitClient();
  late final UpdateChecker _updates = widget.updates ?? UpdateChecker();
  late final DashboardCache _cache = widget.cache ?? DashboardCache();
  late final AppLock _lock = widget.lock ?? AppLock();
  // True, solange die Zahlen auf dem Bildschirm aus der eigenen Kopie des Handys stammen.
  bool _fromCache = false;
  Map<String, dynamic>? _data;
  String? _error;
  bool _loading = false;
  bool _silentLoading = false;
  int _selectedTab = 0;
  DateTime? _lastSuccessfulFetch;
  String _sessionMonthFilter = 'all';
  String _sessionNetworkFilter = 'all';
  String _sessionSiteFilter = 'all';
  String _sessionSearch = '';
  final TextEditingController _searchController = TextEditingController();
  // Der Standort, den das Preis-Radar zeigt (null: alle Standorte).
  String? _radarSite;
  final GlobalKey _radarKey = GlobalKey();
  final GlobalKey _standbyKey = GlobalKey();
  // Lädt das Cockpit im Takt des Servers neu (status.refresh: 10 s beim Laden, sonst 30 s).
  Timer? _refreshTimer;
  bool _inForeground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _checkForUpdate();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refreshTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_inForeground) return;
      _inForeground = true;
      // Zurück aus dem Hintergrund: sofort den aktuellen Stand holen.
      _load(silent: true);
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      // Im Hintergrund nichts abfragen.
      _inForeground = false;
      _refreshTimer?.cancel();
    }
  }

  Duration get _refreshInterval => refreshInterval(_data);

  void _scheduleRefresh() {
    _refreshTimer?.cancel();
    if (!mounted || !_inForeground) return;
    _refreshTimer = Timer(_refreshInterval, () => _load(silent: true));
  }

  Future<void> _checkForUpdate() async {
    final update = await _updates.check();
    if (update == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.showMaterialBanner(
      MaterialBanner(
        leading: Icon(Icons.system_update_outlined, color: AppTheme.accentGreen),
        content: Text(trf('Ladecockpit {0} ist verfügbar (installiert: {1}).', [update.version, appVersion])),
        actions: [
          TextButton(
            onPressed: messenger.hideCurrentMaterialBanner,
            child: Text(tr('Später')),
          ),
          FilledButton(
            onPressed: () async {
              messenger.hideCurrentMaterialBanner();
              final opened = await launchUrl(
                Uri.parse(update.downloadUrl),
                mode: LaunchMode.externalApplication,
              );
              if (!opened && mounted) {
                messenger.showSnackBar(SnackBar(content: Text(trf('Download-Seite: {0}', [update.pageUrl]))));
              }
            },
            child: Text(tr('Update laden')),
          ),
        ],
      ),
    );
  }

  String _fetchTimeLabel(DateTime? value) {
    if (value == null) return tr('Noch kein erfolgreicher Abruf');
    final date = value.toLocal();
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return trf('{0}.{1}.{2}, {3}:{4} Uhr', [day, month, date.year, hour, minute]);
  }

  // silent: Aktualisierung im Takt – ohne Ladeanzeige, damit das Cockpit nicht alle paar Sekunden flackert.
  Future<void> _load({bool silent = false}) async {
    if (_loading || _silentLoading) return;
    _refreshTimer?.cancel();
    if (silent) {
      _silentLoading = true;
    } else {
      setState(() { _loading = true; _error = null; });
    }
    try {
      final data = await _client.dashboard();
      final now = DateTime.now();
      if (mounted) {
        setState(() {
          // Die App folgt der Sprache des Servers (APP_LANG), wie die Web-App.
          appLanguage = languageFrom(data['lang']) ?? appLanguage;
          _data = data;
          _lastSuccessfulFetch = now;
          _fromCache = false;
          _error = null;
        });
      }
      unawaited(_cache.write(data, now));
    } catch (e) {
      // Noch nichts auf dem Bildschirm: die letzten Zahlen zeigen, die das Handy behalten hat.
      final cached = _data == null ? await _cache.read() : null;
      final hint = await _client.connectionHintFor(e);
      if (mounted) {
        setState(() {
          _error = connectionErrorMessage(e, hint: hint);
          if (cached != null) {
            appLanguage = languageFrom(cached.data['lang']) ?? appLanguage;
            _data = cached.data;
            _lastSuccessfulFetch = cached.fetchedAt;
            _fromCache = true;
          }
        });
      }
    } finally {
      _silentLoading = false;
      if (mounted && !silent) setState(() => _loading = false);
      _scheduleRefresh();
    }
  }

  Future<void> _settings() async {
    final urlController = TextEditingController(text: await _client.serverUrl ?? '');
    final secondUrlController = TextEditingController(text: await _client.secondServerUrl ?? '');
    final passwordController = TextEditingController(text: await _client.password ?? '');
    if (!mounted) {
      urlController.dispose();
      secondUrlController.dispose();
      passwordController.dispose();
      return;
    }
    final hasSavedServer = urlController.text.trim().isNotEmpty;
    final previousUrl = urlController.text.trim();
    final showUpdateSwitch = _updates.supported;
    var updateCheck = showUpdateSwitch && await _updates.enabled;
    final showLockSwitch = await _lock.supported;
    final lockBefore = showLockSwitch && await _lock.enabled;
    var appLock = lockBefore;
    if (!mounted) {
      urlController.dispose();
      secondUrlController.dispose();
      passwordController.dispose();
      return;
    }
    try {
      final saved = await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(builder: (context, setDialogState) => AlertDialog(
          title: Row(
            children: [
              Icon(Icons.dns_outlined, color: AppTheme.accentGreen, size: 22),
              SizedBox(width: 10),
              Expanded(child: Text(tr('Serververbindung'))),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: (hasSavedServer ? AppTheme.accentGreen : AppTheme.accentTeal)
                        .withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        hasSavedServer ? Icons.check_circle_outline : Icons.info_outline,
                        color: hasSavedServer ? AppTheme.accentGreen : AppTheme.accentTeal,
                        size: 19,
                      ),
                      SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          hasSavedServer
                              ? tr('Eine Serveradresse ist auf diesem Gerät hinterlegt.')
                              : tr('Hinterlege die Adresse deines Ladecockpit-Servers.'),
                          style: TextStyle(fontSize: 12, height: 1.35),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: 18),
                Text(tr('SERVERZUGRIFF'),
                  style: TextStyle(
                    color: AppTheme.accentGreen,
                    fontSize: 10,
                    letterSpacing: 1.1,
                    fontWeight: FontWeight.w800,
                  )),
                SizedBox(height: 8),
                TextField(
                  controller: urlController,
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.next,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    prefixIcon: Icon(Icons.link_rounded),
                    labelText: tr('Externe Adresse (unterwegs)'),
                    hintText: 'https://ladecockpit.example:8077',
                    helperText: tr('Adresse mit Port, z. B. über Tailscale. Ohne interne Adresse genügt auch die im Heimnetz.'),
                    helperMaxLines: 2,
                  ),
                ),
                SizedBox(height: 12),
                TextField(
                  key: ValueKey('second-url-field'),
                  controller: secondUrlController,
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.next,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    prefixIcon: Icon(Icons.alt_route_rounded),
                    labelText: tr('Interne Adresse (Heimnetz, optional)'),
                    hintText: 'http://192.168.178.30:8077',
                    helperText: tr('Die Adresse im Heimnetz, z. B. http://192.168.178.30:8077. Die App erkennt selbst, wo du bist: im WLAN nimmt sie die interne, über mobile Daten die externe und wechselt, wenn eine nicht antwortet.'),
                    helperMaxLines: 4,
                  ),
                ),
                SizedBox(height: 16),
                Text(tr('ANMELDUNG'),
                  style: TextStyle(
                    color: AppTheme.accentGreen,
                    fontSize: 10,
                    letterSpacing: 1.1,
                    fontWeight: FontWeight.w800,
                  )),
                SizedBox(height: 8),
                TextField(
                  controller: passwordController,
                  obscureText: true,
                  textInputAction: TextInputAction.done,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    prefixIcon: Icon(Icons.lock_outline_rounded),
                    labelText: tr('App-Passwort'),
                    helperText: tr('Optional – nur wenn dein Server ein Passwort verlangt'),
                    helperMaxLines: 2,
                  ),
                ),
                if (showUpdateSwitch) ...[
                  SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: updateCheck,
                    onChanged: (value) => setDialogState(() => updateCheck = value),
                    title: Text(tr('Nach Updates suchen')),
                    subtitle: Text(
                      tr('Fragt beim Start bei GitHub nach der neuesten Version. Es werden keine Ladedaten übertragen.'),
                      style: TextStyle(fontSize: 11, height: 1.35),
                    ),
                  ),
                ],
                if (showLockSwitch)
                  SwitchListTile(
                    key: ValueKey('app-lock-switch'),
                    contentPadding: EdgeInsets.zero,
                    value: appLock,
                    onChanged: (value) => setDialogState(() => appLock = value),
                    title: Text(tr('App sperren')),
                    subtitle: Text(
                      tr('Fragt beim Öffnen nach Fingerabdruck, Gesicht oder der Geräte-PIN.'),
                      style: TextStyle(fontSize: 11, height: 1.35),
                    ),
                  ),
                SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.shield_outlined, size: 16, color: AppTheme.textSecondary),
                    SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        tr('Die Zugangsdaten werden geschützt auf diesem Gerät gespeichert. Die Verbindung erfolgt direkt zu deinem Server.'),
                        style: TextStyle(color: AppTheme.textSecondary, fontSize: 11, height: 1.35),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Abbrechen')),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(context, true),
              icon: Icon(Icons.save_outlined, size: 18),
              label: Text(tr('Speichern & verbinden')),
            ),
          ],
        )),
      );
      if (saved == true) {
        if (showUpdateSwitch) await _updates.setEnabled(updateCheck);
        if (showLockSwitch && appLock != lockBefore) {
          // Beide Richtungen fragen zuerst das Handy: Die Sperre wird nur eingeschaltet,
          // wenn sie funktioniert, und nur ihr Besitzer kann sie abschalten.
          if (await _lock.unlock(tr('Ladecockpit entsperren'))) await _lock.setEnabled(appLock);
        }
        await _client.saveConnection(urlController.text, passwordController.text,
            secondUrl: secondUrlController.text);
        if (urlController.text.trim() != previousUrl) {
          // Ein anderer Server: Seine Zahlen dürfen sich nicht mit den alten mischen.
          await _cache.clear();
          if (mounted) setState(() => _data = null);
        }
        await _load();
      }
    } finally {
      urlController.dispose();
      secondUrlController.dispose();
      passwordController.dispose();
    }
  }

  String _value(dynamic value, {int? digits}) {
    if (value == null) return '–';
    if (value is num && digits != null) return formatNumber(value, digits);
    if (value is double) return formatNumber(value, 1);
    if (value is int) return formatNumber(value, 0);
    if (value is Map || value is List) return '';
    return value.toString();
  }

  Widget _metric(String title, dynamic value, {String suffix = '', int? digits}) {
    final text = _value(value, digits: digits);
    if (text.isEmpty) return SizedBox.shrink();
    return Semantics(
      container: true,
      label: '$title: $text$suffix',
      excludeSemantics: true,
      child: _metricCard(title, text, suffix),
    );
  }

  Widget _metricCard(String title, String text, String suffix) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppTheme.surfaceElevated, AppTheme.surface],
          ),
        ),
        padding: EdgeInsets.fromLTRB(15, 14, 15, 15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: AppTheme.accentTeal,
                    shape: BoxShape.circle,
                  ),
                ),
                SizedBox(width: 7),
                Expanded(
                  child: Text(
                    title.toUpperCase(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppTheme.textSecondary,
                      fontSize: 9,
                      height: 1.25,
                      letterSpacing: 0.8,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 6),
            // Flexible + FittedBox: Der Wert schrumpft statt überzulaufen,
            // wenn ein langer Titel auf einem schmalen Handy zwei Zeilen braucht.
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  '$text$suffix',
                  maxLines: 1,
                  style: TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 23,
                    height: 1.05,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.7,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _homeChargingSummary(Map<String, dynamic>? home) {
    if (home == null || (home['kwh'] == null && home['cost'] == null)) {
      return SizedBox.shrink();
    }
    final energy = home['kwh'] == null ? '–' : _sectionValue('kwh', home['kwh']);
    final cost = home['cost'] == null ? '–' : _sectionValue('total_cost', home['cost']);
    return Card(
      margin: EdgeInsets.only(top: 2, bottom: 10),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: AppTheme.accentTeal.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(Icons.home_outlined,
                color: AppTheme.accentTeal, size: 19),
            ),
            SizedBox(width: 11),
            Expanded(child: Text(tr('Zuhause geladen'),
              style: TextStyle(fontWeight: FontWeight.w600))),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(energy, style: TextStyle(fontWeight: FontWeight.w700)),
                SizedBox(height: 2),
                Text(cost, style: TextStyle(
                  color: AppTheme.textSecondary, fontSize: 11)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _sectionLabel(String key) {
    const labels = <String, String>{
      'soc': 'Akkustand', 'range': 'Reichweite', 'as_of': 'Stand von',
      'floor': 'Akku-Untergrenze', 'target': 'Ladelimit',
      'sessions': 'Ladevorgänge', 'count': 'Anzahl',
      'kwh': 'Geladene Energie', 'cost': 'Ladekosten',
      'charge_cost': 'Reine Ladekosten', 'total_cost': 'Gesamtkosten',
      'avg_price': 'Durchschnittspreis', 'price': 'Preis pro kWh',
      'avg_kw': 'Durchschnittliche Ladeleistung', 'duration_min': 'Ladedauer',
      'idle': 'Standgebühren', 'credit': 'Gutschriften',
      'site': 'Standort', 'operator': 'Betreiber', 'address': 'Adresse',
      'start': 'Beginn', 'end': 'Ende', 'network': 'Ladenetz',
      'date': 'Voraussichtlicher Ladestopp', 'text': 'Prognose',
      'days_to_floor': 'Tage bis zur Untergrenze',
      'rate_pct_day': 'Akkuverlust pro Tag', 'dist_day': 'Strecke pro Tag',
      'plan_saving': 'Mögliche Ersparnis', 'plan_site': 'Empfohlener Standort',
      'plan_date': 'Empfohlenes Datum', 'model': 'Modell', 'trim': 'Ausstattung',
      'paint': 'Farbe', 'wheels': 'Felgen', 'vin': 'Fahrzeug-ID',
      'generation': 'Baureihe',
      'range_at_100': 'Reichweite bei 100 %', 'change_pct': 'Veränderung',
      'since': 'Seit', 'samples': 'Messwerte', 'dc_share': 'Supercharger-Anteil',
      'per_100': 'Kosten pro 100 km', 'kwh_per_100': 'Verbrauch pro 100 km',
      'distance': 'Gefahrene Strecke', 'distance_since': 'Strecke gemessen seit',
      'savings': 'Ersparnis gegenüber Verbrenner',
      'fuel_equivalent': 'Vergleichbare Spritkosten', 'label': 'Bezeichnung',
      'best_time': 'Günstigste Ladezeit', 'best_site': 'Günstigster Standort',
      'best_time_price': 'Preis zur besten Ladezeit',
      'best_site_price': 'Preis am günstigsten Standort',
    };
    return tr(labels[key] ?? key.replaceAll('_', ' ').replaceFirstMapped(
      RegExp(r'^[a-z]'), (match) => match.group(0)!.toUpperCase()));
  }

  String _sectionValue(String key, dynamic value) {
    if (value == null) return '–';
    const percentKeys = {'soc', 'floor', 'target', 'change_pct', 'dc_share'};
    const energyKeys = {'kwh'};
    const moneyKeys = {'cost', 'charge_cost', 'total_cost', 'idle', 'credit',
      'savings', 'fuel_equivalent', 'plan_saving'};
    const priceKeys = {'price', 'avg_price', 'best_time_price', 'best_site_price'};
    const distanceKeys = {'range', 'distance', 'dist_day', 'range_at_100'};
    if (value is num) {
      final digits = priceKeys.contains(key) ? 3
          : moneyKeys.contains(key) || key == 'per_100' ? 2
          : energyKeys.contains(key) || key == 'avg_kw' ||
              percentKeys.contains(key) || key == 'rate_pct_day' ||
              key == 'dist_day' || key == 'kwh_per_100'
              ? 1
              : value is int || value == value.roundToDouble() ? 0 : 1;
      final number = formatNumber(value, digits);
      if (percentKeys.contains(key)) return '$number %';
      if (energyKeys.contains(key)) return trf('{0} kWh', [number]);
      if (moneyKeys.contains(key)) return '$number €';
      if (priceKeys.contains(key)) return trf('{0} €/kWh', [number]);
      if (key == 'dist_day') return trf('{0} km/Tag', [number]);
      if (distanceKeys.contains(key)) return trf('{0} km', [number]);
      if (key == 'avg_kw') return trf('{0} kW', [number]);
      if (key == 'rate_pct_day') return trf('{0} %/Tag', [number]);
      if (key == 'per_100') return trf('{0} €/100 km', [number]);
      if (key == 'kwh_per_100') return trf('{0} kWh/100 km', [number]);
      if (key == 'duration_min') return _durationLabel(value);
      if (key == 'days_to_floor') return trf('{0} Tage', [number]);
      return number;
    }
    if (value is bool) return value ? tr('Ja') : tr('Nein');
    if (key == 'network') return value == 'multipass' ? tr('MultiPass') : tr('Supercharger');
    if (value is String && RegExp(r'^\d{4}-\d{2}-\d{2}T').hasMatch(value)) {
      return _dateTimeLabel(value);
    }
    return value.toString();
  }

  /// Fügt die nicht leeren Teile der Zusammenfassungszeile einer Karte zusammen.
  String? _summaryLine(List<dynamic> parts) {
    final texts = parts
        .map((part) => part?.toString().trim() ?? '')
        .where((part) => part.isNotEmpty)
        .toList();
    return texts.isEmpty ? null : texts.join(' · ');
  }

  String _shortDateLabel(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    if (date == null) return '';
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    return '$day.$month.';
  }

  /// [keys] wählt und ordnet die Zeilen; ohne zeigt die Karte die einfachen
  /// Werte, die der Server geschickt hat. [summary] ist die Zeile unter dem Titel.
  Widget _section(String title, Map<String, dynamic>? values,
      {List<String>? keys, String? summary}) {
    if (values == null || values.isEmpty) return SizedBox.shrink();
    // Interne Felder sagen dem Leser nichts.
    const hidden = {'id', 'url', 'thumb', 'auto', 'push_state', 'currency', 'has_invoice', 'slow'};
    const hideWhenZero = {'idle', 'credit'};
    bool shown(String key, dynamic value) =>
        value != null && value is! Map && value is! List &&
        !(value is String && value.trim().isEmpty) &&
        !(hideWhenZero.contains(key) && value is num && value == 0);
    final entries = keys != null
        ? [
            for (final key in keys)
              if (shown(key, values[key])) MapEntry<String, dynamic>(key, values[key]),
          ]
        : values.entries
            .where((e) => !hidden.contains(e.key) && shown(e.key, e.value))
            .take(8).toList();
    if (entries.isEmpty) return SizedBox.shrink();

    final first = entries.first;
    final summaryText = summary ??
        '${_sectionLabel(first.key)} · ${_sectionValue(first.key, first.value)}';
    final sectionIcon = switch (title) {
      'Letzter Ladevorgang' => Icons.ev_station_rounded,
      'Gesamt' => Icons.insights_rounded,
      'Ladeprognose' => Icons.battery_charging_full_rounded,
      'Fahrzeug' => Icons.directions_car_rounded,
      _ => Icons.tune_rounded,
    };

    return Card(
      margin: EdgeInsets.only(top: 5, bottom: 5),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: PageStorageKey<String>('section-$title'),
          initiallyExpanded: false,
          tilePadding: EdgeInsets.symmetric(horizontal: 16, vertical: 2),
          childrenPadding: EdgeInsets.fromLTRB(16, 0, 16, 12),
          leading: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppTheme.accentGreen.withValues(alpha: 0.09),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(sectionIcon, color: AppTheme.accentGreen, size: 19),
          ),
          title: Text(tr(title),
            style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(summaryText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
          children: [
            for (var i = 0; i < entries.length; i++) ...[
              if (i > 0) Divider(height: 1),
              Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: Text(_sectionLabel(entries[i].key),
                      style: TextStyle(color: AppTheme.textSecondary))),
                    SizedBox(width: 12),
                    Flexible(child: Text(
                      _sectionValue(entries[i].key, entries[i].value),
                      textAlign: TextAlign.end,
                      style: TextStyle(fontWeight: FontWeight.w600))),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Map<String, dynamic>? _map(dynamic value) =>
      value is Map<String, dynamic> ? value : null;

  // Eine Ladung gilt als günstig oder teuer, wenn sie so weit (pro kWh) von deinem Durchschnitt entfernt ist.
  static const _priceToneGap = 0.03;

  /// Eine Liste von Optionen zur Auswahl als Blatt von unten. `current` bekommt einen Haken.
  Future<String?> _pickOption(String title, Map<String, String> options, String? current) {
    return showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(title, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            ),
            for (final entry in options.entries)
              ListTile(
                key: ValueKey('option-${entry.key}'),
                title: Text(entry.value, maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: entry.key == current ? Icon(Icons.check, color: AppTheme.accentGreen) : null,
                onTap: () => Navigator.pop(sheetContext, entry.key),
              ),
          ],
        ),
      ),
    );
  }

  Widget _sessionMetric(String label, String value, IconData icon, {Color? dot}) {
    final highlighted = label == tr('Kosten');
    final accent = highlighted ? AppTheme.accentGreen : AppTheme.textSecondary;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: (highlighted ? AppTheme.accentGreen : AppTheme.surface)
            .withValues(alpha: highlighted ? 0.09 : 0.55),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: highlighted
            ? AppTheme.accentGreen.withValues(alpha: 0.18)
            : AppTheme.border.withValues(alpha: 0.7)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: accent),
          SizedBox(width: 7),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AppTheme.textSecondary)),
                SizedBox(height: 3),
                Row(children: [
                  if (dot != null) ...[
                    Container(width: 8, height: 8,
                      decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
                    SizedBox(width: 5),
                  ],
                  Flexible(child: Text(value, maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w800,
                      color: highlighted ? AppTheme.accentGreen : AppTheme.textPrimary))),
                ]),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sessions(dynamic raw) {
    final items = raw is List ? raw.whereType<Map<String, dynamic>>().toList() : <Map<String, dynamic>>[];
    // Die Seite zeigt unter einer leeren Liste ihren eigenen Bereich „noch keine Ladungen“.
    if (items.isEmpty) return SizedBox.shrink();

    String monthKey(Map<String, dynamic> item) {
      final date = DateTime.tryParse(item['start']?.toString() ?? '')?.toLocal();
      if (date == null) return '';
      return '${date.year}-${date.month.toString().padLeft(2, '0')}';
    }

    String monthLabel(String key) {
      final parts = key.split('-');
      if (parts.length != 2) return key;
      const names = ['Januar', 'Februar', 'März', 'April', 'Mai', 'Juni',
        'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember'];
      final index = int.tryParse(parts[1]);
      if (index == null || index < 1 || index > 12) return key;
      return '${tr(names[index - 1])} ${parts[0]}';
    }

    String dateLabel(dynamic value) {
      final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
      if (date == null) return tr('Datum unbekannt');
      final day = date.day.toString().padLeft(2, '0');
      final month = date.month.toString().padLeft(2, '0');
      final hour = date.hour.toString().padLeft(2, '0');
      final minute = date.minute.toString().padLeft(2, '0');
      return trf('{0}.{1}.{2} · {3}:{4} Uhr', [day, month, date.year, hour, minute]);
    }

    String number(dynamic value, {int digits = 1}) {
      final parsed = value is num ? value : num.tryParse(value?.toString() ?? '');
      return parsed == null ? '–' : formatNumber(parsed, digits);
    }

    final months = items.map(monthKey).where((v) => v.isNotEmpty).toSet().toList()
      ..sort((a, b) => b.compareTo(a));
    final sites = items.map((s) => s['site']?.toString() ?? '')
      .where((v) => v.isNotEmpty).toSet().toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final networks = items.map((s) => s['network']?.toString() ?? 'supercharger')
      .where((v) => v.isNotEmpty).toSet().toList()..sort();

    // Keep dropdown values valid when refreshed data no longer contains a previous selection.
    final selectedMonth = months.contains(_sessionMonthFilter) ? _sessionMonthFilter : 'all';
    final selectedNetwork = networks.contains(_sessionNetworkFilter) ? _sessionNetworkFilter : 'all';
    final selectedSite = sites.contains(_sessionSiteFilter) ? _sessionSiteFilter : 'all';

    // Standortnamen ohne das Heimatland, wie der Server sie nennt ("place").
    final placeOf = <String, String>{
      for (final s in items)
        if ((s['site']?.toString() ?? '').isNotEmpty)
          s['site'].toString(): s['place']?.toString() ?? s['site'].toString(),
    };
    final searchWords = _sessionSearch.toLowerCase().split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty).toList();
    bool searchMatches(Map<String, dynamic> session) {
      if (searchWords.isEmpty) return true;
      final text = [session['site'], session['operator'], session['address']]
        .map((value) => value?.toString() ?? '').join(' ').toLowerCase();
      return searchWords.every(text.contains);
    }
    final filtered = items.where((session) {
      final monthMatches = selectedMonth == 'all' ||
        monthKey(session) == selectedMonth;
      final networkMatches = selectedNetwork == 'all' ||
        (session['network']?.toString() ?? 'supercharger') == selectedNetwork;
      final siteMatches = selectedSite == 'all' ||
        (session['site']?.toString() ?? '') == selectedSite;
      return monthMatches && networkMatches && siteMatches && searchMatches(session);
    }).toList();

    // Dein eigener Durchschnittspreis pro kWh, um eine teure Ladung auf einen Blick von einer günstigen zu unterscheiden.
    double pricedKwh = 0, pricedCost = 0;
    for (final session in items) {
      final price = session['list_price'] ?? session['price'];
      if (price is num && session['kwh'] is num) {
        pricedKwh += (session['kwh'] as num).toDouble();
        pricedCost += price.toDouble() * (session['kwh'] as num).toDouble();
      }
    }
    final averagePrice = pricedKwh > 0 ? pricedCost / pricedKwh : null;
    Color priceTone(num price) {
      final average = averagePrice;
      if (average == null || (price - average).abs() < _priceToneGap) return AppTheme.textSecondary;
      return price < average ? AppTheme.accentGreen : AppTheme.warning;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeading(tr('Ladevorgänge'),
          trailing: '${filtered.length} / ${items.length}'),
        Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: TextField(
            key: ValueKey('session-search'),
            controller: _searchController,
            onChanged: (value) => setState(() => _sessionSearch = value.trim()),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: tr('Ort oder Betreiber suchen'),
              prefixIcon: Icon(Icons.search),
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
        Builder(builder: (context) {
          final filtersActive = selectedMonth != 'all' ||
              selectedNetwork != 'all' || selectedSite != 'all';
          String networkLabel(String value) => value == 'multipass' ? tr('MultiPass') :
              value == 'supercharger' ? tr('Supercharger') : value;
          Widget chip(String keyName, String label, String current,
              Map<String, String> options, ValueChanged<String> onPicked) {
            final active = current != 'all';
            final value = options[current] ?? current;
            return Padding(
              padding: EdgeInsets.only(right: 8),
              child: InputChip(
                key: ValueKey('filter-$keyName'),
                label: Text(active ? value : label),
                avatar: active ? null : Icon(Icons.arrow_drop_down, size: 18),
                selected: active,
                showCheckmark: false,
                onPressed: () async {
                  final picked = await _pickOption(label, options, current);
                  if (picked != null) onPicked(picked);
                },
                onDeleted: active ? () => onPicked('all') : null,
                deleteButtonTooltipMessage: tr('Filter entfernen'),
              ),
            );
          }
          double sum(String field) => filtered.fold<double>(0,
              (total, session) => total + (session[field] is num ? (session[field] as num).toDouble() : 0));
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Wrap statt seitlichem Scrollen: Auf einem schmalen Handy säße der dritte Chip außerhalb des Bildschirms.
              Wrap(
                key: ValueKey('session-filter'),
                runSpacing: 2,
                children: [
                  chip('month', tr('Zeitraum'), selectedMonth,
                    {'all': tr('Alle Monate'), for (final m in months) m: monthLabel(m)},
                    (value) => setState(() => _sessionMonthFilter = value)),
                  chip('network', tr('Netzwerk'), selectedNetwork,
                    {'all': tr('Alle Netzwerke'), for (final n in networks) n: networkLabel(n)},
                    (value) => setState(() => _sessionNetworkFilter = value)),
                  chip('site', tr('Standort'), selectedSite,
                    {'all': tr('Alle Standorte'), for (final site in sites) site: placeOf[site] ?? site},
                    (value) => setState(() => _sessionSiteFilter = value)),
                ],
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(4, 6, 4, 8),
                child: Text(
                  key: ValueKey('session-summary'),
                  [
                    filtered.length == 1 ? tr('1 Ladevorgang') : trf('{0} Ladevorgänge', [filtered.length]),
                    trf('{0} kWh', [formatNumber(sum('kwh'), 1)]),
                    '${formatNumber(sum('cost'), 2)} €',
                  ].join(' · '),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppTheme.textSecondary),
                ),
              ),
              if (filtered.isEmpty)
                Card(child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(searchWords.isNotEmpty
                          ? trf('Keine Ladevorgänge für „{0}“ gefunden.', [_sessionSearch])
                          : tr('Keine Ladevorgänge für diese Filter gefunden.')),
                      if (filtersActive)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            key: ValueKey('filter-reset'),
                            onPressed: () => setState(() {
                              _sessionMonthFilter = 'all';
                              _sessionNetworkFilter = 'all';
                              _sessionSiteFilter = 'all';
                            }),
                            icon: Icon(Icons.filter_alt_off, size: 17),
                            label: Text(tr('Filter zurücksetzen')),
                          ),
                        ),
                    ],
                  ),
                )),
            ],
          );
        }),
        ...filtered.take(100).map((session) {
          final site = session['place']?.toString() ?? session['site']?.toString() ??
            tr('Unbekannter Standort');
          final networkValue = session['network']?.toString() ?? 'supercharger';
          final network = networkValue == 'multipass' ? tr('MultiPass') :
            networkValue == 'supercharger' ? tr('Supercharger') : networkValue;
          final kwhValue = session['kwh'];
          final costValue = session['cost'];
          final kwh = kwhValue == null ? null : number(kwhValue);
          final cost = costValue == null ? null : number(costValue, digits: 2);
          final currency = session['currency']?.toString() ?? 'EUR';
          final currencyLabel = currency == 'EUR' ? '€' : currency;
          final invoice = session['has_invoice'] == true;
          final price = session['list_price'] ?? session['price'];
          final metrics = <Widget>[
            if (kwh != null)
              _sessionMetric(tr('Energie'), trf('{0} kWh', [kwh]), Icons.bolt),
            if (cost != null)
              _sessionMetric(tr('Kosten'), '$cost $currencyLabel', Icons.euro),
            if (price is num)
              _sessionMetric(trf('{0}/kWh', [currencyLabel]), formatNumber(price, 2), Icons.sell_outlined,
                dot: priceTone(price)),
          ];
          return Card(
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _showSessionDetails(session),
              child: Padding(
                padding: EdgeInsets.fromLTRB(13, 10, 13, 11),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: (invoice ? AppTheme.accentGreen : AppTheme.accentTeal)
                              .withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          invoice ? Icons.receipt_long_outlined : Icons.ev_station,
                          size: 19,
                          color: invoice ? AppTheme.accentGreen : AppTheme.accentTeal,
                        ),
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(site, maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontWeight: FontWeight.w600)),
                            SizedBox(height: 3),
                            Text(
                              '${dateLabel(session['start'])} · ${network}${invoice ? tr(' · Rechnung vorhanden') : ''}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppTheme.textSecondary),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right, color: AppTheme.textSecondary),
                    ]),
                    if (metrics.isNotEmpty) ...[
                      SizedBox(height: 9),
                      Divider(height: 1),
                      SizedBox(height: 8),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final columns = constraints.maxWidth < 350 ? 1 : metrics.length.clamp(1, 3);
                          final metricWidth = (constraints.maxWidth - (columns - 1) * 8) / columns;
                          return Wrap(
                            spacing: 8,
                            runSpacing: 10,
                            children: [
                              for (final metric in metrics)
                                SizedBox(width: metricWidth, child: metric),
                            ],
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        }),
        if (filtered.length > 50)
          Padding(
            padding: EdgeInsets.all(8),
            child: Text(tr('Es werden die ersten 50 Treffer angezeigt.'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppTheme.textSecondary)),
          ),
      ],
    );
  }

  String _dateTimeLabel(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    if (date == null) return '–';
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return trf('{0}.{1}.{2}, {3}:{4} Uhr', [day, month, date.year, hour, minute]);
  }

  String _numberLabel(dynamic value, {int digits = 2, String suffix = ''}) {
    final parsed = value is num ? value : num.tryParse(value?.toString() ?? '');
    return parsed == null ? '–' : '${formatNumber(parsed, digits)}$suffix';
  }

  String _durationLabel(dynamic value) {
    final minutes = value is num ? value.round() : int.tryParse(value?.toString() ?? '');
    if (minutes == null) return '–';
    final hours = minutes ~/ 60;
    final rest = minutes % 60;
    return hours > 0 ? trf('{0} Std. {1} Min.', [hours, rest]) : trf('{0} Min.', [rest]);
  }

  Widget _detailRow(String label, String value) => Padding(
    padding: EdgeInsets.symmetric(vertical: 7),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(label, style: TextStyle(color: AppTheme.textSecondary))),
        SizedBox(width: 12),
        Flexible(child: Text(value, textAlign: TextAlign.end,
          style: TextStyle(fontWeight: FontWeight.w600))),
      ],
    ),
  );

  Widget _detailGroup(String title, List<Widget> rows) {
    if (rows.isEmpty) return SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.labelLarge?.copyWith(
            color: Theme.of(context).colorScheme.primary,
            fontWeight: FontWeight.w700,
          )),
          SizedBox(height: 4),
          ...rows,
        ],
      ),
    );
  }

  /// Lässt den Nutzer sagen, wer eine Station betreibt. Gibt true zurück, wenn etwas gespeichert wurde.
  Future<bool> _assignOperator(String site, String? current) async {
    List<String> known = [];
    try {
      known = await _client.knownOperators();
    } catch (_) {
      // Die Liste ist eine Hilfe; einen Namen einzutippen funktioniert auch ohne sie.
    }
    if (!mounted) return false;
    final controller = TextEditingController(text: current ?? '');
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final typed = controller.text.trim().toLowerCase();
          final suggestions = known
              .where((name) => typed.isEmpty || name.toLowerCase().contains(typed))
              .where((name) => name.toLowerCase() != typed)
              .take(8)
              .toList();
          return AlertDialog(
            title: Text(tr('Wer betreibt diese Station?')),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(trf('{0} · gilt für alle Ladungen an dieser Station, auch die bisherigen.', [site]),
                    style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                  SizedBox(height: 12),
                  TextField(
                    key: ValueKey('operator-name'),
                    controller: controller,
                    autofocus: true,
                    maxLength: 60,
                    textCapitalization: TextCapitalization.words,
                    onChanged: (_) => setDialogState(() {}),
                    decoration: InputDecoration(
                      labelText: tr('Betreiber'),
                      hintText: tr('z. B. Fastned'),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  if (suggestions.isNotEmpty)
                    Wrap(
                      spacing: 6,
                      runSpacing: 2,
                      children: [
                        for (final name in suggestions)
                          ActionChip(
                            label: Text(name),
                            onPressed: () => setDialogState(() => controller.text = name),
                          ),
                      ],
                    ),
                ],
              ),
            ),
            actions: [
              if ((current ?? '').isNotEmpty)
                TextButton(
                  key: ValueKey('operator-remove'),
                  onPressed: () => Navigator.pop(dialogContext, ''),
                  child: Text(tr('Zuordnung entfernen')),
                ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(tr('Abbrechen')),
              ),
              FilledButton(
                key: ValueKey('operator-save'),
                onPressed: controller.text.trim().isEmpty
                    ? null
                    : () => Navigator.pop(dialogContext, controller.text.trim()),
                child: Text(tr('Speichern')),
              ),
            ],
          );
        },
      ),
    );
    if (result == null || !mounted) return false;
    try {
      await _client.assignOperator(site, result);
      if (!mounted) return true;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(result.isEmpty ? tr('Zuordnung entfernt') : trf('Betreiber gespeichert: {0}', [result]))));
      await _load();
      return true;
    } catch (error) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(error))));
      return false;
    }
  }

  /// Blendet einen Tipp der Einrichtungsprüfung aus (ID null: zeigt die ausgeblendeten Tipps wieder) und lädt neu.
  Future<void> _hideHint(String? id) async {
    try {
      await _client.hideHint(id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(id == null ? tr('Tipps werden wieder gezeigt') : tr('Tipp ausgeblendet'))));
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(error))));
    }
  }

  Future<void> _showSessionDetails(Map<String, dynamic> session) async {
    final site = session['site']?.toString() ?? tr('Unbekannter Standort');
    final currency = session['currency']?.toString() ?? 'EUR';
    final currencySymbol = currency == 'EUR' ? '€' : currency;
    final networkValue = session['network']?.toString() ?? 'supercharger';
    final network = networkValue == 'multipass' ? tr('MultiPass')
        : networkValue == 'supercharger' ? tr('Supercharger') : networkValue;
    final invoice = session['has_invoice'] == true;
    final sessionId = session['id']?.toString();
    final energyValue = session['kwh'] is num
        ? session['kwh'] as num
        : num.tryParse(session['kwh']?.toString() ?? '');
    final costValue = session['cost'] is num
        ? session['cost'] as num
        : num.tryParse(session['cost']?.toString() ?? '');
    final effectivePrice = energyValue != null && energyValue > 0 &&
            costValue != null
        ? costValue / energyValue
        : null;
    String? textValue(String key) {
      final value = session[key];
      if (value == null || value.toString().trim().isEmpty) return null;
      return value.toString();
    }
    final timingRows = <Widget>[
      if (textValue('start') != null)
        _detailRow(tr('Beginn'), _dateTimeLabel(session['start'])),
      if (textValue('end') != null)
        _detailRow(tr('Ende'), _dateTimeLabel(session['end'])),
      if (session['duration_min'] != null)
        _detailRow(tr('Ladedauer'), _durationLabel(session['duration_min'])),
    ];
    final costRows = <Widget>[
      if (session['kwh'] != null)
        _detailRow(tr('Geladene Energie'), _numberLabel(session['kwh'], suffix: tr(' kWh'))),
      if (session['cost'] != null)
        _detailRow(tr('Gesamtkosten'), _numberLabel(session['cost'], suffix: ' $currencySymbol')),
      if (session['charge_cost'] != null)
        _detailRow(tr('Ladekosten'), _numberLabel(session['charge_cost'], suffix: ' $currencySymbol')),
      if (session['idle'] != null)
        _detailRow(tr('Standgebühren'), _numberLabel(session['idle'], suffix: ' $currencySymbol')),
      if (session['credit'] != null)
        _detailRow(tr('Gutschrift von Tesla'), _numberLabel(session['credit'], suffix: ' $currencySymbol')),
      if (session['price'] != null)
        _detailRow(tr('Preis pro kWh'), _numberLabel(session['price'], digits: 3, suffix: trf(' {0}/kWh', [currencySymbol]))),
      if (session['price'] == null && effectivePrice != null)
        _detailRow(tr('Effektivpreis (berechnet)'),
          _numberLabel(effectivePrice, digits: 3, suffix: trf(' {0}/kWh', [currencySymbol]))),
      if (session['avg_kw'] != null)
        _detailRow(tr('Durchschnittsleistung'), _numberLabel(session['avg_kw'], suffix: tr(' kW'))),
      if (session['start_soc'] != null)
        _detailRow(tr('Start-Ladestand'), _numberLabel(session['start_soc'], digits: 0, suffix: ' %')),
    ];
    final locationRows = <Widget>[
      if (textValue('operator') != null)
        _detailRow(tr('Betreiber'), textValue('operator')!),
      if (textValue('address') != null)
        _detailRow(tr('Adresse'), textValue('address')!),
    ];

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            title: Text(tr('Ladevorgang')),
            leading: IconButton(
              icon: Icon(Icons.close),
              tooltip: tr('Schließen'),
              onPressed: () => Navigator.pop(dialogContext),
            ),
          ),
          body: ListView(
            padding: EdgeInsets.fromLTRB(20, 12, 20, 28),
            children: [
              Text(site,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800)),
              if (textValue('address') != null) ...[
                SizedBox(height: 4),
                SelectableText(textValue('address')!,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppTheme.textSecondary)),
              ],
              SizedBox(height: 8),
              if (energyValue != null || costValue != null)
                Card(
                  margin: EdgeInsets.only(bottom: 8),
                  child: Padding(
                    padding: EdgeInsets.all(10),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (energyValue != null)
                          SizedBox(
                            width: 142,
                            child: _sessionMetric(
                              tr('Geladen'),
                              _numberLabel(energyValue, digits: 1, suffix: tr(' kWh')),
                              Icons.bolt_rounded,
                            ),
                          ),
                        if (costValue != null)
                          SizedBox(
                            width: 142,
                            child: _sessionMetric(
                              tr('Gesamtkosten'),
                              _numberLabel(costValue, suffix: ' $currencySymbol'),
                              Icons.euro_rounded,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  Chip(
                    avatar: Icon(Icons.ev_station, size: 16),
                    label: Text(network),
                  ),
                  if (invoice)
                    Chip(
                      avatar: Icon(Icons.receipt_long, size: 16),
                      label: Text(tr('Rechnung vorhanden')),
                    ),
                ],
              ),
              if (networkValue == 'multipass')
                Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text(tr('MultiPass: Laden bei einem anderen Anbieter, abgerechnet über Tesla.'),
                    style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
                ),
              _detailGroup(tr('ZEITRAUM'), timingRows),
              _detailGroup(tr('ENERGIE UND KOSTEN'), costRows),
              _detailGroup(tr('STANDORT'), locationRows),
              // Nur Fremdstationen: Tesla sagt nicht, wer sie betreibt, also kann der Nutzer es tun.
              if (networkValue == 'multipass' && !_fromCache && session['site'] != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: ValueKey('assign-operator'),
                    onPressed: () async {
                      final saved = await _assignOperator(session['site'].toString(), textValue('operator'));
                      if (saved && dialogContext.mounted) Navigator.pop(dialogContext);
                    },
                    icon: Icon(Icons.edit_outlined, size: 17),
                    label: Text(textValue('operator') == null
                        ? tr('Betreiber zuordnen')
                        : tr('Betreiber korrigieren')),
                  ),
                ),
              if (!invoice)
                Padding(
                  padding: EdgeInsets.only(top: 18),
                  child: Text(tr('Für diesen Ladevorgang ist keine Rechnung hinterlegt.'),
                    style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
                ),
            ],
          ),
          bottomNavigationBar: invoice && sessionId != null
              ? SafeArea(
                  minimum: EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: FilledButton.icon(
                    onPressed: () {
                      Navigator.pop(dialogContext);
                      _showInvoice(sessionId, site);
                    },
                    icon: Icon(Icons.receipt_long),
                    label: Text(tr('Rechnung öffnen')),
                  ),
                )
              : null,
        ),
      ),
    );
  }

  /// Was der Monat mit einem Verbrenner gekostet hätte, wie die Web-App es zeigt.
  Widget _fuelCompare(Map<String, dynamic>? compare, Map<String, dynamic>? month) {
    final fuel = compare?['fuel'];
    final equivalent = month?['fuel_equivalent'];
    final savings = month?['savings'];
    if (fuel is! Map || equivalent is! num || savings is! num) return SizedBox.shrink();
    final consumption = fuel['consumption'];
    final dailyPrice = month?['fuel_price'];
    final price = dailyPrice is num ? dailyPrice : fuel['price'];
    final distance = month?['distance'];
    final per100 = month?['per_100'];
    String euro(num value) => '${formatNumber(value, 2)} €';
    final priceText = price is num ? formatNumber(price, 3) : '–';
    final consumptionText = consumption is num ? formatNumber(consumption, 1) : '–';
    final carLine = dailyPrice is num
        ? trf('Verbrenner ({0} L/100 km · Ø {1} €/L je Tag)', [consumptionText, priceText])
        : fuel['source'] == 'paid'
            ? trf('Verbrenner ({0} L/100 km · {1} €/L bezahlt)', [consumptionText, priceText])
            : trf('Verbrenner ({0} L/100 km · {1} €/L)', [consumptionText, priceText]);
    final tesla = equivalent - savings;
    final good = savings >= 0;
    Widget line(String label, String value, {Color? color, bool bold = false}) => Padding(
          padding: EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(label, style: TextStyle(
                color: bold ? AppTheme.textPrimary : AppTheme.textSecondary,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w400))),
              SizedBox(width: 12),
              Text(value, style: TextStyle(color: color ?? AppTheme.textPrimary,
                fontWeight: bold ? FontWeight.w800 : FontWeight.w600)),
            ],
          ),
        );
    return Semantics(
      container: true,
      label: trf('Vergleich mit Verbrenner: {0} {1}, Tesla {2}, gespart {3}',
        [carLine, euro(equivalent), euro(tesla), euro(savings)]),
      excludeSemantics: true,
      child: Card(
        key: ValueKey('fuel-compare'),
        margin: EdgeInsets.only(top: 10, bottom: 4),
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.local_gas_station_outlined, color: AppTheme.accentGreen, size: 18),
                  SizedBox(width: 8),
                  Expanded(child: Text(
                    distance is num
                        ? trf('Vergleich mit Verbrenner · {0} km', [formatNumber(distance, 0)])
                        : tr('Vergleich mit Verbrenner'),
                    style: TextStyle(fontWeight: FontWeight.w800))),
                ],
              ),
              SizedBox(height: 8),
              line(carLine, euro(equivalent)),
              line(per100 is num ? trf('Tesla ({0} € pro 100 km)', [formatNumber(per100, 2)]) : tr('Tesla'),
                euro(tesla)),
              Divider(height: 14),
              line(tr('Gespart'), euro(savings),
                color: good ? AppTheme.accentGreen : AppTheme.warning, bold: true),
            ],
          ),
        ),
      ),
    );
  }

  /// Hinweise zur Einrichtung und Entitäten, die nichts Brauchbares liefern. Ausgeblendet, wenn alles in Ordnung ist.
  Widget _setupCheck(Map<String, dynamic>? setup) {
    final checks = setup?['checks'];
    if (checks is! Map) return SizedBox.shrink();
    final hints = checks['hints'] is List
        ? (checks['hints'] as List).whereType<Map>().toList() : <Map>[];
    final entities = checks['entities'] is List
        ? (checks['entities'] as List).whereType<Map>().toList() : <Map>[];
    final bad = entities.where((e) => e['ok'] == false).toList();
    // Noch nicht erledigte Einrichtungsschritte (ein Pflichtschritt öffnet die Karte).
    final steps = checks['steps'] is List
        ? (checks['steps'] as List).whereType<Map>().toList() : <Map>[];
    final openSteps = steps.where((step) =>
        step['status'] == 'todo' || step['status'] == 'problem' || step['status'] == 'waiting').toList();
    final requiredOpen = openSteps.where((step) => step['required'] == true).toList();
    // Vom Nutzer ausgeblendete Tipps (Server vor 0.23.4 senden keine)
    final hidden = checks['hidden'] is num ? (checks['hidden'] as num).toInt() : 0;
    if (hints.isEmpty && bad.isEmpty && openSteps.isEmpty) return SizedBox.shrink();
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(color: AppTheme.textSecondary, height: 1.35);
    return Card(
      key: ValueKey('setup-check'),
      margin: EdgeInsets.only(top: 2, bottom: 10),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: PageStorageKey<String>('setup-check'),
          initiallyExpanded: bad.isNotEmpty || requiredOpen.isNotEmpty,
          leading: Icon(bad.isNotEmpty || requiredOpen.isNotEmpty ? Icons.error_outline : Icons.tips_and_updates_outlined,
            color: bad.isNotEmpty || requiredOpen.isNotEmpty ? AppTheme.warning : AppTheme.accentTeal),
          title: Text(tr('Einrichtung prüfen'), style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(
            requiredOpen.isNotEmpty
                ? trf('Nächster Schritt: {0}', [requiredOpen.first['title'] ?? ''])
                : bad.isNotEmpty
                    ? trf('{0} von {1} Entitäten prüfen', [bad.length, entities.length])
                    : trf('{0} Tipps für mehr Auswertungen', [hints.length]),
            maxLines: 2, overflow: TextOverflow.ellipsis),
          childrenPadding: EdgeInsets.fromLTRB(16, 0, 16, 14),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final step in openSteps)
              Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: MergeSemantics(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(step['status'] == 'problem' ? Icons.priority_high_rounded
                          : step['status'] == 'todo' ? Icons.arrow_forward_rounded : Icons.more_horiz,
                        color: step['status'] == 'waiting' ? AppTheme.textSecondary : AppTheme.warning, size: 18),
                      SizedBox(width: 8),
                      Expanded(child: Text('${step['title'] ?? ''}: ${step['text'] ?? ''}', style: muted)),
                    ],
                  ),
                ),
              ),
            for (final entity in bad)
              Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.priority_high_rounded, color: AppTheme.warning, size: 18),
                    SizedBox(width: 8),
                    Expanded(child: Text(
                      '${entity['label'] ?? entity['role']}: ${entity['problem'] ?? ''}\n${entity['entity'] ?? ''}',
                      style: muted)),
                  ],
                ),
              ),
            for (final hint in hints)
              Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(hint['level'] == 'missing' ? Icons.info_outline : Icons.lightbulb_outline,
                      color: hint['level'] == 'missing' ? AppTheme.warning : AppTheme.accentTeal, size: 18),
                    SizedBox(width: 8),
                    Expanded(child: Text(hint['text']?.toString() ?? '', style: muted)),
                    if (hint['dismissable'] == true && hint['id'] != null)
                      IconButton(
                        key: ValueKey('hint-hide-${hint['id']}'),
                        onPressed: () => _hideHint(hint['id'].toString()),
                        icon: Icon(Icons.close_rounded, size: 18, color: AppTheme.textSecondary),
                        tooltip: tr('Tipp ausblenden'),
                        visualDensity: VisualDensity.compact,
                        constraints: BoxConstraints(minWidth: 44, minHeight: 44),
                        padding: EdgeInsets.zero,
                      ),
                  ],
                ),
              ),
            if (checks['hidden_note'] is String && hints.isNotEmpty)
              Text(checks['hidden_note'] as String, style: muted),
            if (hidden > 0)
              TextButton(
                key: ValueKey('hints-show'),
                onPressed: () => _hideHint(null),
                style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: Size(0, 44)),
                child: Text(trf('Ausgeblendete Tipps wieder zeigen ({0})', [hidden])),
              ),
          ],
        ),
      ),
    );
  }

  /// Scrollt die Liste, in der [from] steht, bis das Widget mit [key] zu sehen ist. Die Liste baut
  /// nur, was nahe am Bildschirm liegt; ein Ziel weiter unten gibt es also noch nicht: Bildschirm
  /// für Bildschirm nach unten, bis es gebaut ist, dann ins Bild holen.
  Future<void> _scrollToKey(BuildContext from, GlobalKey key) async {
    final position = Scrollable.maybeOf(from)?.position;
    for (var step = 0; step < 60 && key.currentContext == null && position != null; step++) {
      if (position.pixels >= position.maxScrollExtent) break;
      position.jumpTo((position.pixels + position.viewportDimension * 0.8)
          .clamp(position.minScrollExtent, position.maxScrollExtent).toDouble());
      await WidgetsBinding.instance.endOfFrame;
    }
    final target = key.currentContext;
    if (target != null && target.mounted) {
      await Scrollable.ensureVisible(target, duration: Duration(milliseconds: 350), curve: Curves.easeOutCubic);
    }
  }

  /// Die Tipps des Servers als Karten; jede führt zu dem, worum es geht.
  Widget _insightCards(dynamic raw) {
    final tips = raw is List
        ? raw.whereType<Map<String, dynamic>>()
            .where((tip) => tip['kind'] != 'fuel' && (tip['text']?.toString() ?? '').isNotEmpty)
            .toList()
        : <Map<String, dynamic>>[];
    if (tips.isEmpty) return SizedBox.shrink();
    final siteRadar = _data?['site_radar'] is List
        ? (_data?['site_radar'] as List).whereType<Map<String, dynamic>>().toList()
        : <Map<String, dynamic>>[];
    IconData iconOf(String? kind) => switch (kind) {
          'slot' => Icons.schedule,
          'tariff' => Icons.nightlight_outlined,
          'site' => Icons.location_on_outlined,
          'idle' => Icons.timer_outlined,
          'speed' => Icons.speed,
          'credit' => Icons.redeem_outlined,
          'reference' => Icons.sell_outlined,
          'price' => Icons.price_change_outlined,
          'climate' => Icons.thermostat_outlined,
          'season' => Icons.wb_sunny_outlined,
          'standby' => Icons.battery_alert_outlined,
          'tires' => Icons.tire_repair,
          _ => Icons.bolt,
        };
    Widget? actionOf(Map<String, dynamic> tip) {
      final action = tip['action'];
      if (action is! Map) return null;
      final go = action['go'];
      if (go == 'radar') {
        final site = action['site']?.toString();
        final known = siteRadar.where((r) => r['site_name'] == site).toList();
        final label = known.isNotEmpty
            ? trf('Radar für {0}', [known.first['site'] ?? site])
            : tr('Zum Preisradar');
        return Builder(
          builder: (buttonContext) => TextButton(
            onPressed: () {
              setState(() => _radarSite = known.isNotEmpty ? site : null);
              _scrollToKey(buttonContext, _radarKey);
            },
            child: Text(label),
          ),
        );
      }
      if (go == 'sessions') {
        final query = action['query']?.toString() ?? '';
        return TextButton(
          onPressed: () => setState(() {
            _selectedTab = 1;
            _sessionSearch = query;
            _searchController.text = query;
          }),
          child: Text(tr('Zu den Ladevorgängen')),
        );
      }
      if (go == 'standby' && _data?['standby'] is Map) {
        return Builder(
          builder: (buttonContext) => TextButton(
            onPressed: () => _scrollToKey(buttonContext, _standbyKey),
            child: Text(tr('Zum Standverlust')),
          ),
        );
      }
      if (go == 'month') {
        return TextButton(
          onPressed: () => setState(() => _selectedTab = 0),
          child: Text(tr('Zum Monatsüberblick')),
        );
      }
      return null;
    }
    return Column(
      key: ValueKey('insight-cards'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeading(tr('Was auffällt'), icon: Icons.lightbulb_outline),
        for (final tip in tips)
          Card(
            child: Padding(
              padding: EdgeInsets.fromLTRB(14, 12, 10, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MergeSemantics(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(iconOf(tip['kind']?.toString()),
                          color: tip['kind'] == 'idle' || tip['kind'] == 'speed'
                              ? AppTheme.warning : AppTheme.accentTeal,
                          size: 19),
                        SizedBox(width: 10),
                        Expanded(child: Text(tip['text'].toString(),
                          style: TextStyle(height: 1.35))),
                      ],
                    ),
                  ),
                  if (actionOf(tip) case final action?)
                    Align(alignment: Alignment.centerRight, child: action)
                  else
                    SizedBox(height: 8),
                ],
              ),
            ),
          ),
      ],
    );
  }

  /// Akkuverlust im Stand und – wenn HA die Zustände liefert – wofür der Strom draufgeht.
  Widget _standby(dynamic raw) {
    if (raw is! Map) return SizedBox.shrink();
    final pctDay = raw['pct_day'];
    if (pctDay is! num) return SizedBox.shrink();
    final drain = raw['drain'] is Map ? raw['drain'] as Map : null;
    final parts = drain?['parts'] is List
        ? (drain!['parts'] as List).whereType<Map>().where((p) => (p['share'] as num? ?? 0) >= 0.01).toList()
        : <Map>[];
    String partName(String? key) => switch (key) {
          'sleep' => tr('Schlaf'),
          'awake' => tr('Wach ohne erkennbaren Grund'),
          'sentry' => tr('Wächter-Modus'),
          'climate' => tr('Klima & Vorklimatisieren'),
          'cop' => tr('Überhitzungsschutz der Kabine'),
          'heater' => tr('Akkuheizung'),
          'unknown' => tr('Ohne Empfang'),
          _ => key ?? '',
        };
    String stateName(String key) => switch (key) {
          'awake' => tr('wach/schlafend'),
          'sentry' => tr('Wächter-Modus'),
          'climate' => tr('Klima'),
          'cop' => tr('Überhitzungsschutz (kühlt aktiv)'),
          'precondition' => tr('Vorklimatisieren'),
          'heater' => tr('Akkuheizung'),
          _ => key,
        };
    final missing = drain?['missing'] is List
        ? (drain!['missing'] as List).map((k) => k.toString()).toList()
        : <String>[];
    if (missing.contains('climate')) missing.remove('precondition');
    final maxShare = parts.fold<double>(0.01, (m, p) => (p['share'] as num).toDouble() > m ? (p['share'] as num).toDouble() : m);
    final small = TextStyle(fontSize: 12, color: AppTheme.textSecondary, height: 1.35);
    String? note;
    if (drain != null) {
      final source = drain['source'];
      if (source == 'learned') {
        note = trf('Schätzung aus {0} Standzeiten: aufgeteilt danach, was lief; die Leistung je Verbraucher ist aus deinen eigenen Daten gerechnet. Die echte Aufteilung gibt Tesla nicht heraus.',
            [drain['periods']]);
      } else if (source == 'estimate') {
        note = tr('Schätzung mit typischen Leistungswerten: aufgeteilt danach, was lief. Ab 10 Standzeiten rechnet Ladecockpit mit deinen eigenen Daten.');
      } else if (source == 'too_little') {
        note = trf('Die Aufteilung nach Verbrauchern erscheint nach {0} Standzeiten mit erfassten Zuständen (bisher {1}).',
            [drain['need'] ?? 3, drain['periods'] ?? 0]);
      }
    }
    return Column(
      key: _standbyKey,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeading(tr('Akku-Verlust im Stand'), icon: Icons.battery_alert_outlined),
        Card(
          child: Padding(
            padding: EdgeInsets.fromLTRB(14, 14, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  label: trf('{0} Prozent Akku pro Tag im Stand', [formatNumber(pctDay, 1)]),
                  excludeSemantics: true,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('${formatNumber(pctDay, 1)} %',
                          style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
                      SizedBox(width: 8),
                      Padding(
                        padding: EdgeInsets.only(bottom: 5),
                        child: Text(tr('pro Tag'), style: small),
                      ),
                    ],
                  ),
                ),
                if (raw['kwh_day'] is num)
                  Text(
                    raw['cost_month'] is num
                        ? trf('{0} kWh/Tag · {1} € im Monat',
                            [formatNumber(raw['kwh_day'] as num, 2), formatNumber(raw['cost_month'] as num, 2)])
                        : trf('{0} kWh/Tag', [formatNumber(raw['kwh_day'] as num, 2)]),
                    style: small,
                  ),
                if (parts.isNotEmpty) ...[
                  SizedBox(height: 12),
                  Text(tr('Wofür der Strom draufgeht'), style: TextStyle(fontWeight: FontWeight.w600)),
                  for (final part in parts)
                    MergeSemantics(
                      child: Padding(
                        key: ValueKey('drain-${part['key']}'),
                        padding: EdgeInsets.only(top: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              spacing: 8,
                              children: [
                                Text(partName(part['key']?.toString())),
                                Text(part['kwh_day'] is num
                                    ? trf('{0} % · {1} kWh/Tag', [
                                        formatNumber((part['share'] as num) * 100, 0),
                                        formatNumber(part['kwh_day'] as num, 2)])
                                    : trf('{0} % · {1} %/Tag', [
                                        formatNumber((part['share'] as num) * 100, 0),
                                        formatNumber(part['pct_day'] as num? ?? 0, 1)])),
                              ],
                            ),
                            SizedBox(height: 4),
                            ExcludeSemantics(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: ((part['share'] as num) / maxShare).clamp(0.0, 1.0).toDouble(),
                                  minHeight: 7,
                                  backgroundColor: AppTheme.border,
                                  color: part['key'] == 'sleep' || part['key'] == 'unknown'
                                      ? AppTheme.textSecondary : AppTheme.accentGreen,
                                ),
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(trf('{0} h am Tag', [formatNumber(part['hours_day'] as num? ?? 0, 1)]), style: small),
                          ],
                        ),
                      ),
                    ),
                  if (drain?['wakes_day'] is num) ...[
                    SizedBox(height: 10),
                    Text(trf('Im Stand {0}× am Tag geweckt', [formatNumber(drain!['wakes_day'] as num, 1)]), style: small),
                  ],
                ],
                if (note != null) ...[
                  SizedBox(height: 10),
                  Text(note, style: small),
                ],
                if (missing.isNotEmpty) ...[
                  SizedBox(height: 8),
                  Text(trf('Für die Aufteilung diese Entitäten in Home Assistant einschalten: {0}',
                      [missing.map(stateName).join(', ')]), style: small.copyWith(color: AppTheme.warning)),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Kosten pro 100 km des Tesla neben dem Verbrenner, Monat für Monat.
  Widget _per100Chart(dynamic rawMonths) {
    final months = rawMonths is List
        ? rawMonths.whereType<Map<String, dynamic>>()
            .where((month) => month['key'] is String && month['per_100'] is num)
            .toList()
        : <Map<String, dynamic>>[];
    if (months.isEmpty || !months.any((month) => month['fuel_per_100'] is num)) {
      return SizedBox.shrink();
    }
    months.sort((a, b) => a['key'].toString().compareTo(b['key'].toString()));
    num maxValue = 0.01;
    for (final month in months) {
      for (final value in [month['per_100'], month['fuel_per_100']]) {
        if (value is num && value > maxValue) maxValue = value;
      }
    }
    String label(String key) {
      final parts = key.split('-');
      return parts.length == 2 ? '${parts[1]}.${parts[0].substring(2)}' : key;
    }
    Widget bar(num? value, Color color) => Expanded(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: FractionallySizedBox(
              heightFactor: value == null ? 0.01 : (value / maxValue).clamp(0.01, 1.0).toDouble(),
              child: Container(
                margin: EdgeInsets.symmetric(horizontal: 1.5),
                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.vertical(top: Radius.circular(4))),
              ),
            ),
          ),
        );
    final fuelColor = AppTheme.textSecondary.withValues(alpha: 0.55);
    final summary = months.map((month) => trf('{0}: Tesla {1} €, Verbrenner {2} €', [
          label(month['key'].toString()),
          formatNumber(month['per_100'] as num, 2),
          month['fuel_per_100'] is num ? formatNumber(month['fuel_per_100'] as num, 2) : '–',
        ])).join('; ');
    return Column(
      key: ValueKey('per100-chart'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeading(tr('Pro 100 km: Tesla und Verbrenner'), icon: Icons.compare_arrows_rounded),
        Card(
          child: Padding(
            padding: EdgeInsets.fromLTRB(14, 16, 14, 12),
            child: Column(
              children: [
                Semantics(
                  label: summary,
                  excludeSemantics: true,
                  child: SizedBox(
                    height: 150,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (final month in months)
                          Expanded(
                            child: Padding(
                              padding: EdgeInsets.symmetric(horizontal: 4),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  bar(month['per_100'] as num?, AppTheme.accentGreen),
                                  bar(month['fuel_per_100'] is num ? month['fuel_per_100'] as num : null, fuelColor),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                SizedBox(height: 6),
                ExcludeSemantics(
                  child: Row(
                    children: [
                      for (final month in months)
                        Expanded(child: Text(label(month['key'].toString()), textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 10, color: AppTheme.textSecondary))),
                    ],
                  ),
                ),
                SizedBox(height: 10),
                Wrap(
                  spacing: 14,
                  runSpacing: 8,
                  children: [
                    _costLegend(AppTheme.accentGreen, tr('Tesla')),
                    _costLegend(fuelColor, tr('Verbrenner')),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _shareBackup() async {
    try {
      final bytes = await _client.backupZip();
      final directory = await getTemporaryDirectory();
      final stamp = DateTime.now().toIso8601String().substring(0, 10);
      final file = File('${directory.path}/ladecockpit-sicherung-$stamp.zip');
      await file.writeAsBytes(bytes, flush: true);
      if (!mounted) return;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'application/zip')],
          subject: tr('Ladecockpit Datensicherung'),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(error))),
      );
    }
  }

  static const _radarMinSlotSessions = 3;
  static const _radarMinSiteSessions = 2;

  Widget _radarBest({required IconData icon, required String label, dynamic price}) => Row(
        children: [
          Icon(icon, color: AppTheme.accentTeal, size: 17),
          SizedBox(width: 7),
          Expanded(child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12,
              color: price is num ? AppTheme.textPrimary : AppTheme.textSecondary))),
          if (price is num)
            Text(trf('{0} €/kWh', [formatNumber(price, 2)]),
              style: TextStyle(color: AppTheme.accentGreen, fontWeight: FontWeight.w800, fontSize: 13)),
        ],
      );

  /// Preis in Neben- und Hauptzeit je Standort aus den eigenen Rechnungen. Von einem älteren Server nichts.
  Widget _tariffs(dynamic raw) {
    if (raw is! Map) return SizedBox.shrink();
    final sites = raw['sites'] is List
        ? (raw['sites'] as List).whereType<Map<String, dynamic>>().toList()
        : <Map<String, dynamic>>[];
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(color: AppTheme.textSecondary, height: 1.35);
    Widget price(String label, dynamic value, Color color) => Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(label, style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
            Text(value is num ? '${formatNumber(value, 2)} €' : '–',
              style: TextStyle(fontWeight: FontWeight.w800, color: color)),
          ],
        );
    return Column(
      key: ValueKey('tariffs'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(4, 14, 4, 4),
          child: Text(tr('Nacht- und Tagpreis je Standort'),
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: AppTheme.textSecondary, fontWeight: FontWeight.w700)),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Text(tr('Viele Supercharger sind nachts und früh morgens günstiger (Nebenzeit) als tagsüber (Hauptzeit). Die Preise stammen aus deinen Rechnungen; die genauen Uhrzeiten zeigt die Tesla-App.'),
            style: muted),
        ),
        if (sites.isEmpty)
          Card(child: Padding(
            padding: EdgeInsets.all(14),
            child: Text(tr('Sobald du an einem Standort einmal nachts und einmal tagsüber geladen hast, stehen hier seine beiden Preise.'),
              style: muted),
          )),
        for (final site in sites)
          Card(
            child: Padding(
              padding: EdgeInsets.all(14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(site['site']?.toString() ?? '–', maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontWeight: FontWeight.w700)),
                        if (site['off_times'] is List && (site['off_times'] as List).isNotEmpty)
                          Text(trf('Nebenzeit erlebt um {0} Uhr', [(site['off_times'] as List).join(', ')]),
                            style: muted),
                      ],
                    ),
                  ),
                  SizedBox(width: 12),
                  price(tr('Nebenzeit'), site['offpeak'], AppTheme.accentGreen),
                  SizedBox(width: 14),
                  price(tr('Hauptzeit'), site['peak'], AppTheme.textPrimary),
                ],
              ),
            ),
          ),
        if (raw['saving'] is num && (raw['saving'] as num) > 0)
          Padding(
            padding: EdgeInsets.fromLTRB(4, 6, 4, 0),
            child: Text(
              trf('Deine {0} kWh aus der Hauptzeit an diesen Standorten hätten in der Nebenzeit {1} € weniger gekostet.',
                [formatNumber(raw['peak_kwh'] is num ? raw['peak_kwh'] as num : 0, 0),
                 formatNumber(raw['saving'] as num, 2)]),
              style: Theme.of(context).textTheme.bodySmall),
          ),
      ],
    );
  }

  Widget _priceRadar(dynamic rawSlots, dynamic rawSites, [dynamic rawTariffs, dynamic rawSiteRadar]) {
    // Das Radar eines Standorts, wenn einer gewählt ist und der Server es hat.
    final siteRadar = rawSiteRadar is List
        ? rawSiteRadar.whereType<Map<String, dynamic>>().toList()
        : <Map<String, dynamic>>[];
    final chosen = siteRadar.where((r) => r['site_name'] != null && r['site_name'] == _radarSite).toList();
    final selectedSite = chosen.isEmpty ? null : chosen.first;
    final shownSlots = selectedSite != null ? selectedSite['slots'] : rawSlots;
    final slots = shownSlots is List
        ? shownSlots.whereType<Map<String, dynamic>>()
            .where((slot) => slot['sessions'] is num && (slot['sessions'] as num) > 0)
            .toList()
        : <Map<String, dynamic>>[];
    final sites = rawSites is List
        ? rawSites.whereType<Map<String, dynamic>>().take(8).toList()
        : <Map<String, dynamic>>[];
    if (slots.isEmpty && sites.isEmpty) return SizedBox.shrink();
    // Der niedrigste Preis gewinnt. Ein Eintrag mit nur ein oder zwei Ladungen dahinter wird
    // trotzdem genannt, mit dem Hinweis, dass er auf wenig beruht.
    int sessionsOf(Map<String, dynamic> row) =>
        row['sessions'] is num ? (row['sessions'] as num).round() : 0;
    Map<String, dynamic>? cheapestOf(Iterable<Map<String, dynamic>> rows) {
      Map<String, dynamic>? best;
      for (final row in rows) {
        if (row['avg_price'] is! num || sessionsOf(row) < 1) continue;
        if (best == null || (row['avg_price'] as num) < (best['avg_price'] as num)) best = row;
      }
      return best;
    }
    final cheapestSlot = cheapestOf(slots);
    final cheapestSite = cheapestOf(sites);
    String sessionsLabel(int count) =>
        count == 1 ? tr('1 Ladevorgang') : trf('{0} Ladevorgänge', [count]);
    // „nur 1 Ladevorgang“ hinter einem günstigsten Eintrag, der auf wenig beruht.
    String fewNote(Map<String, dynamic> row, int minSessions) => sessionsOf(row) >= minSessions
        ? ''
        : trf(' (nur {0})', [sessionsLabel(sessionsOf(row))]);

    Widget priceValue(dynamic value, {bool highlighted = false}) =>
        Container(
          padding: EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: (highlighted ? AppTheme.accentGreen : AppTheme.accentTeal)
                .withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: (highlighted ? AppTheme.accentGreen : AppTheme.border)
                  .withValues(alpha: highlighted ? 0.35 : 1),
            ),
          ),
          child: Text(
            value is num ? trf('{0} €/kWh', [formatNumber(value, 2)]) : '–',
            textAlign: TextAlign.end,
            style: TextStyle(
              color: highlighted ? AppTheme.accentGreen : AppTheme.textPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        );

    return Column(
      key: _radarKey,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(4, 0, 4, 10),
          child: Text(tr('Historische Durchschnittswerte aus deinen erfassten Ladevorgängen – keine Live-Tarife.'),
            style: TextStyle(color: AppTheme.textSecondary, fontSize: 11)),
        ),
        _sectionHeading(tr('Preisradar')),
        if (siteRadar.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: Wrap(
              key: ValueKey('radar-sites'),
              spacing: 6,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  label: Text(tr('Alle Standorte')),
                  selected: selectedSite == null,
                  onSelected: (_) => setState(() => _radarSite = null),
                ),
                for (final site in siteRadar)
                  ChoiceChip(
                    label: Text('${site['site'] ?? site['site_name']} · ${site['sessions'] ?? ''}'),
                    selected: identical(site, selectedSite),
                    onSelected: (_) => setState(() => _radarSite = site['site_name']?.toString()),
                  ),
              ],
            ),
          ),
        Card(
          key: ValueKey('radar-summary'),
          margin: EdgeInsets.only(bottom: 12),
          child: Container(
            width: double.infinity,
            padding: EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  AppTheme.accentGreen.withValues(alpha: 0.11),
                  AppTheme.surface,
                ],
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.savings_outlined, color: AppTheme.accentGreen, size: 18),
                    SizedBox(width: 8),
                    Expanded(child: Text(tr('Hier lädst du am günstigsten'),
                      style: TextStyle(fontWeight: FontWeight.w800))),
                  ],
                ),
                SizedBox(height: 10),
                _radarBest(
                  icon: Icons.schedule,
                  label: cheapestSlot == null
                      ? tr('Ladezeit · noch keine Ladevorgänge')
                      : trf('Ladezeit · {0}', [[cheapestSlot['label'], cheapestSlot['range']]
                          .where((part) => part != null && part.toString().isNotEmpty)
                          .join(', ')]) + fewNote(cheapestSlot, _radarMinSlotSessions),
                  price: cheapestSlot?['avg_price'],
                ),
                SizedBox(height: 8),
                Container(height: 1, color: AppTheme.border),
                SizedBox(height: 8),
                _radarBest(
                  icon: Icons.location_on_outlined,
                  label: cheapestSite == null
                      ? tr('Standort · noch keine Ladevorgänge')
                      : trf('Standort · {0}', [cheapestSite['label'] ?? cheapestSite['site'] ?? '–']) +
                          fewNote(cheapestSite, _radarMinSiteSessions),
                  price: cheapestSite?['avg_price'],
                ),
              ],
            ),
          ),
        ),
        if (slots.isNotEmpty) ...[
          Padding(
            padding: EdgeInsets.fromLTRB(4, 4, 4, 6),
            child: Text(tr('Tarif nach Ladezeit'), style: TextStyle(color: AppTheme.textSecondary)),
          ),
          ...slots.map((slot) {
            final label = slot['label']?.toString() ?? tr('Zeitfenster');
            final range = slot['range']?.toString() ?? '';
            final count = sessionsOf(slot);
            final isCheapest = identical(slot, cheapestSlot);
            final fewSessions = count < _radarMinSlotSessions;
            return MergeSemantics(child: Card(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(isCheapest ? Icons.savings_outlined : Icons.schedule,
                          color: isCheapest ? AppTheme.accentGreen : AppTheme.textSecondary,
                          size: 19),
                        SizedBox(width: 9),
                        Expanded(
                          child: Text('${label}${isCheapest ? tr(' · Günstigste Zeit') : ''}',
                            maxLines: 2, overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontWeight: FontWeight.w600)),
                        ),
                        SizedBox(width: 8),
                        priceValue(slot['avg_price'], highlighted: isCheapest),
                      ],
                    ),
                    Padding(
                      padding: EdgeInsets.only(left: 28, top: 4),
                      child: Text(
                        [
                          range.isEmpty ? tr('Zeitfenster') : range,
                          sessionsLabel(count),
                          if (fewSessions) tr('noch wenig aussagekräftig'),
                        ].join(' · '),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppTheme.textSecondary)),
                    ),
                  ],
                ),
              ),
            ));
          }),
        ],
        _tariffs(rawTariffs),
        if (sites.isNotEmpty) ...[
          Padding(
            padding: EdgeInsets.fromLTRB(4, 14, 4, 6),
            child: Text(tr('Deine häufigsten Ladestandorte'),
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: AppTheme.textSecondary, fontWeight: FontWeight.w700)),
          ),
          Card(
            child: ExpansionTile(
              key: PageStorageKey<String>('top-sites'),
              initiallyExpanded: false,
              leading: Icon(Icons.ev_station, color: AppTheme.accentTeal),
              title: Text(trf('{0} Ladestandorte', [sites.length]),
                style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(
                cheapestSite == null
                    ? tr('Durchschnittspreise und Ladehäufigkeit')
                    : trf('Günstigster Standort: {0} €/kWh', [formatNumber(cheapestSite['avg_price'] as num, 2)]),
                maxLines: 1, overflow: TextOverflow.ellipsis,
              ),
              children: sites.map((site) {
                final label = site['label']?.toString() ??
                    site['site']?.toString() ?? tr('Unbekannter Standort');
                final network = site['network'] == 'multipass' ? tr('MultiPass') : tr('Supercharger');
                final count = sessionsOf(site);
                final kwh = _numberLabel(site['kwh'], digits: 1, suffix: tr(' kWh'));
                final address = site['address']?.toString();
                final isCheapest = identical(site, cheapestSite);
                return Padding(
                  padding: EdgeInsets.fromLTRB(16, 9, 16, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(isCheapest ? Icons.savings_outlined : Icons.location_on_outlined,
                            color: isCheapest ? AppTheme.accentGreen : AppTheme.textSecondary,
                            size: 19),
                          SizedBox(width: 9),
                          Expanded(
                            child: Text('${label}${isCheapest ? tr(' · Günstigster') : ''}',
                              maxLines: 2, overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontWeight: FontWeight.w600)),
                          ),
                          SizedBox(width: 8),
                          priceValue(site['avg_price'], highlighted: isCheapest),
                        ],
                      ),
                      Padding(
                        padding: EdgeInsets.only(left: 28, top: 4),
                        child: Text(trf('{0} · {1} · {2}{3}', [network, sessionsLabel(count), kwh, address != null && address.isNotEmpty ? '\n$address' : '']),
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: AppTheme.textSecondary)),
                      ),
                    ],
                  ),
                );              }).toList(),
            ),
          ),
        ],
        Padding(
          padding: EdgeInsets.fromLTRB(4, 4, 4, 0),
          child: Text(tr('Preiswerte basieren auf den erfassten Rechnungsdaten und sind keine Live-Tarife.'),
            style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
        ),
      ],
    );
  }

  Future<void> _shareInvoicePdf(String sessionId, String site) async {
    try {
      final bytes = await _client.invoicePdf(sessionId);
      final directory = await getTemporaryDirectory();
      final name = sessionId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      final file = File('${directory.path}/ladecockpit-rechnung-$name.pdf');
      await file.writeAsBytes(bytes, flush: true);
      if (!mounted) return;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'application/pdf')],
          subject: trf('Rechnung · {0}', [site]),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(error))),
      );
    }
  }

  Future<void> _shareInvoiceZip(String month) async {
    try {
      final bytes = await _client.invoiceZip(month);
      final directory = await getTemporaryDirectory();
      final file = File('${directory.path}/ladecockpit-rechnungen-$month.zip');
      await file.writeAsBytes(bytes, flush: true);
      if (!mounted) return;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'application/zip')],
          text: trf('Ladecockpit – Rechnungen {0}', [month]),
          subject: trf('Ladecockpit Rechnungen {0}', [month]),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(error))),
      );
    }
  }

  Future<void> _showMonthlyReport(String month, {bool year = false}) async {
    try {
      final metadata = year
          ? await _client.yearReportPages(month)
          : await _client.monthReportPages(month);
      final pages = metadata['pages'] as int;
      final headers = await _client.requestHeaders();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog.fullscreen(
          child: Scaffold(
            appBar: AppBar(
              title: Text(year ? trf('Jahresübersicht · {0}', [month]) : trf('Monatsbericht · {0}', [month])),
              leading: IconButton(
                icon: Icon(Icons.close),
                onPressed: () => Navigator.pop(dialogContext),
              ),
            ),
            body: Column(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Container(
                    width: double.infinity,
                    padding: EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: AppTheme.accentTeal.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(Icons.assessment_outlined,
                            color: AppTheme.accentTeal),
                        ),
                        SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(year ? tr('JAHRESÜBERSICHT') : tr('MONATSAUSWERTUNG'),
                                style: TextStyle(fontSize: 10, letterSpacing: 1.1,
                                  color: AppTheme.textSecondary, fontWeight: FontWeight.w700)),
                              SizedBox(height: 3),
                              Text(year ? tr('Deine Ladekosten im Jahr') : tr('Dein Ladebericht'),
                                style: TextStyle(fontWeight: FontWeight.w700)),
                            ],
                          ),
                        ),
                        SizedBox(width: 8),
                        Text('${pages} ${pages == 1 ? tr('Seite') : tr('Seiten')}',
                          style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: Zoomable(child: ListView.builder(
                    padding: EdgeInsets.fromLTRB(8, 8, 8, 24),
                    itemCount: pages,
                    itemBuilder: (context, index) => Padding(
                      padding: EdgeInsets.only(bottom: 12),
                      child: FutureBuilder<Uri>(
                        future: year
                            ? _client.yearReportPageUri(month, index + 1)
                            : _client.monthReportPageUri(month, index + 1),
                        builder: (context, snapshot) {
                          if (snapshot.hasError) {
                            return Padding(
                              padding: EdgeInsets.all(24),
                              child: Text(tr('Seite konnte nicht geladen werden.')),
                            );
                          }
                          if (!snapshot.hasData) {
                            return SizedBox(
                              height: 240,
                              child: Center(child: CircularProgressIndicator()),
                            );
                          }
                          return Image.network(snapshot.data.toString(), headers: headers,
                            fit: BoxFit.contain,
                            loadingBuilder: (context, child, progress) => progress == null
                                ? child
                                : SizedBox(
                                    height: 240,
                                    child: Center(child: CircularProgressIndicator()),
                                  ),
                            errorBuilder: (_, _, _) => Padding(
                              padding: EdgeInsets.all(24),
                              child: Text(tr('Seite konnte nicht geladen werden.')),
                            ));
                        },
                      ),
                    ),
                  )),
                ),
              ],
            ),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(error))),
      );
    }
  }

  Future<void> _showCsvExport() async {
    try {
      final csv = await _client.csvExport();
      if (!mounted) return;
      final rows = LineSplitter().convert(csv);
      final preview = rows.take(8).join('\n');
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(tr('CSV-Export')),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: SelectableText(
                trf('{0}{1} Zeilen insgesamt', [rows.length > 8 ? '$preview\n…\n' : '$preview\n', rows.length]),
                style: TextStyle(fontFamily: 'monospace', fontSize: 11),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(tr('Schließen')),
            ),
            FilledButton.icon(
              onPressed: () async {
                final directory = await getTemporaryDirectory();
                final file = File('${directory.path}/ladecockpit-sessions.csv');
                await file.writeAsString(csv, encoding: utf8, flush: true);
                if (!dialogContext.mounted) return;
                Navigator.pop(dialogContext);
                await SharePlus.instance.share(
                  ShareParams(
                    files: [XFile(file.path, mimeType: 'text/csv')],
                    text: tr('Ladecockpit – Ladevorgänge als CSV'),
                    subject: tr('Ladecockpit CSV-Export'),
                  ),
                );
              },
              icon: Icon(Icons.copy),
              label: Text(tr('CSV teilen / speichern')),
            ),
          ],
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(error))),
      );
    }
  }

  Widget _costLegend(Color color, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(width: 9, height: 9, decoration: BoxDecoration(
        color: color, borderRadius: BorderRadius.circular(2))),
      SizedBox(width: 6),
      Text(label, style: TextStyle(color: AppTheme.textSecondary, fontSize: 11)),
    ],
  );

  Widget _costDevelopment(dynamic rawMonths) {
    final months = rawMonths is List
        ? rawMonths.whereType<Map<String, dynamic>>()
            .where((month) => month['key'] is String).toList()
        : <Map<String, dynamic>>[];
    if (months.isEmpty) return SizedBox.shrink();

    // Die API liefert Monate teilweise neueste zuerst; die Anzeige soll
    // unabhängig davon chronologisch von alt nach neu laufen.
    months.sort((a, b) => a['key'].toString().compareTo(b['key'].toString()));

    num amount(dynamic value) =>
        value is num ? value : num.tryParse(value?.toString() ?? '') ?? 0;
    num totalCost(Map<String, dynamic> month) =>
        amount(month['cost']) + amount(month['home_cost']);
    int? ordinal(String key) {
      final parts = key.split('-');
      if (parts.length != 2 || parts[0].length != 4 || parts[1].length != 2) return null;
      final year = int.tryParse(parts[0]);
      final month = int.tryParse(parts[1]);
      if (year == null || month == null || month < 1 || month > 12) return null;
      return year * 12 + month;
    }

    final values = months.map(totalCost).toList();
    final latestMonth = months.last;
    final latestKey = latestMonth['key'].toString();
    final latestParts = latestKey.split('-');
    final latestLabel = latestParts.length == 2
        ? '${latestParts[1]}.${latestParts[0]}' : latestKey;
    final averageCost = values.fold<num>(0, (sum, value) => sum + value) / values.length;

    Widget summaryMetric(String label, String value, String detail, IconData icon,
        {bool compact = false}) =>
        Expanded(
          child: Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: EdgeInsets.all(compact ? 9 : 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: compact ? 16 : 18, color: AppTheme.accentGreen),
                  SizedBox(height: compact ? 5 : 8),
                  Text(label, maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppTheme.textSecondary)),
                  SizedBox(height: 3),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(value, style: TextStyle(
                      fontSize: compact ? 16 : 18, fontWeight: FontWeight.w800)),
                  ),
                  Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppTheme.textSecondary)),
                ],
              ),
            ),
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeading(tr('Kostenentwicklung'),
          icon: Icons.trending_up_rounded, trailing: trf('{0} Monate', [months.length])),
        LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 370;
            return Row(
              children: [
                summaryMetric(tr('Letzter Monat'), '${formatNumber(values.last, 2)} €',
                  latestLabel, Icons.calendar_month_outlined, compact: compact),
                SizedBox(width: compact ? 7 : 10),
                summaryMetric(tr('Monatsdurchschnitt'), '${formatNumber(averageCost, 2)} €',
                  trf('über {0} Monate', [months.length]), Icons.show_chart, compact: compact),
              ],
            );
          },
        ),
        SizedBox(height: 8),
        Card(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Column(
              children: [
                ...List.generate(months.length, (index) {
                  final month = months[index];
                  final total = values[index];
                  final publicCost = amount(month['cost']);
                  final homeCostKnown = month['home_cost'] is num ||
                      num.tryParse(month['home_cost']?.toString() ?? '') != null;
                  final homeEnergyKnown = month['home_kwh'] is num ||
                      num.tryParse(month['home_kwh']?.toString() ?? '') != null;
                  final homeCost = amount(month['home_cost']);
                  final publicEnergy = amount(month['kwh']);
                  final homeEnergy = amount(month['home_kwh']);
                  final homeCostLabel = !homeEnergyKnown
                      ? tr('nicht erfasst')
                      : homeCostKnown ? '${formatNumber(homeCost, 2)} €'
                      : tr('Preis nicht hinterlegt');
                  final publicFlex = (publicCost * 1000).round().clamp(0, 100000000);
                  final homeFlex = (homeCost * 1000).round().clamp(0, 100000000);
                  final key = month['key'].toString();
                  final parts = key.split('-');
                  final label = parts.length == 2 ? '${parts[1]}.${parts[0]}' : key;
                  String? comparison;
                  Color? comparisonColor;
                  if (index > 0) {
                    final previous = months[index - 1];
                    final currentOrdinal = ordinal(key);
                    final previousOrdinal = ordinal(previous['key'].toString());
                    final previousHomeEnergyKnown = previous['home_kwh'] is num ||
                        num.tryParse(previous['home_kwh']?.toString() ?? '') != null;
                    final previousHomeCostKnown = previous['home_cost'] is num ||
                        num.tryParse(previous['home_cost']?.toString() ?? '') != null;
                    final sameHomeCostCoverage = homeEnergyKnown == previousHomeEnergyKnown &&
                        homeCostKnown == previousHomeCostKnown;
                    if (currentOrdinal != null && previousOrdinal != null &&
                        currentOrdinal - previousOrdinal == 1 && sameHomeCostCoverage) {
                      final previousTotal = totalCost(previous);
                      if (previousTotal > 0) {
                        final difference = total - previousTotal;
                        final percentage = difference / previousTotal * 100;
                        final sign = difference > 0 ? '+' : '';
                        comparison = trf('{0}{1} € ({2}{3} %) gegenüber Vormonat', [sign, formatNumber(difference, 2), sign, formatNumber(percentage, 1)]);
                        comparisonColor = difference > 0 ? AppTheme.warning :
                            difference < 0 ? AppTheme.accentGreen : AppTheme.textSecondary;
                      } else {
                        comparison = tr('Vormonat ohne erfasste Kosten – kein Prozentvergleich');
                        comparisonColor = AppTheme.textSecondary;
                      }
                    }
                  }
                  return Padding(
                    padding: EdgeInsets.symmetric(vertical: 7),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final compact = constraints.maxWidth < 370;
                            Widget bar = ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: SizedBox(
                                height: 10,
                                child: Row(children: [
                                  if (publicFlex > 0)
                                    Expanded(flex: publicFlex, child: Container(
                                      color: Theme.of(context).colorScheme.primary)),
                                  if (homeFlex > 0)
                                    Expanded(flex: homeFlex, child: Container(
                                      color: Colors.lightBlueAccent)),
                                  if (publicFlex == 0 && homeFlex == 0)
                                    Expanded(child: Container(color: AppTheme.border)),
                                ]),
                              ),
                            );
                            if (compact) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(child: Text(label,
                                        style: TextStyle(color: AppTheme.textSecondary))),
                                      Text('${formatNumber(total, 2)} €',
                                        style: TextStyle(fontWeight: FontWeight.w700)),
                                    ],
                                  ),
                                  SizedBox(height: 7),
                                  bar,
                                ],
                              );
                            }
                            return Row(
                              children: [
                                SizedBox(width: 54, child: Text(label,
                                  style: TextStyle(color: AppTheme.textSecondary))),
                                Expanded(child: bar),
                                SizedBox(width: 12),
                                SizedBox(width: 76, child: Text('${formatNumber(total, 2)} €',
                                  textAlign: TextAlign.end,
                                  style: TextStyle(fontWeight: FontWeight.w600))),
                              ],
                            );
                          },
                        ),
                        Theme(
                          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                          child: ExpansionTile(
                            key: PageStorageKey<String>('month-$key'),
                            tilePadding: EdgeInsets.only(left: 48, right: 4),
                            childrenPadding: EdgeInsets.only(left: 54, right: 4, bottom: 8),
                            dense: true,
                            visualDensity: VisualDensity.compact,
                            title: Text(
                              trf('{0} kWh · {1} öffentliche Ladevorgänge', [formatNumber(publicEnergy + (homeEnergyKnown ? homeEnergy : 0), 1), amount(month['sessions']).round()]),
                              style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                            children: [
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  trf('Öffentlich: {0} € · Zuhause: {1}\nEnergie: öffentlich {2} kWh · zuhause {3}', [formatNumber(publicCost, 2), homeCostLabel, formatNumber(publicEnergy, 1), homeEnergyKnown ? trf('{0} kWh', [formatNumber(homeEnergy, 1)]) : tr('nicht erfasst')]),
                                  style: TextStyle(color: AppTheme.textSecondary, fontSize: 11)),
                              ),
                              if (comparison != null)
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: Padding(
                                    padding: EdgeInsets.only(top: 6),
                                    child: Text(comparison,
                                      style: TextStyle(color: comparisonColor, fontSize: 11)),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (index != months.length - 1) SizedBox(height: 3),
                      ],
                    ),
                  );
                }),
                Divider(height: 20),
                Wrap(
                  spacing: 14,
                  runSpacing: 8,
                  children: [
                    _costLegend(Theme.of(context).colorScheme.primary, tr('Öffentlich')),
                    _costLegend(Colors.lightBlueAccent, tr('Zuhause · erfasste Kosten')),
                  ],
                ),
                SizedBox(height: 8),
                Align(alignment: Alignment.centerLeft,
                  child: Text(tr('Nicht erfasste Heimladekosten werden nicht als 0 € gewertet. Balken zeigen nur bekannte Kosten; Vergleiche berücksichtigen nur die erfassten Beträge.'),
                    style: TextStyle(color: AppTheme.textSecondary, fontSize: 11))),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _exports(dynamic rawMonths, dynamic rawYears) {
    final years = rawYears is List ? rawYears.whereType<int>().toList() : <int>[];
    num amount(dynamic value) =>
        value is num ? value : num.tryParse(value?.toString() ?? '') ?? 0;
    final months = rawMonths is List
        ? rawMonths.whereType<Map<String, dynamic>>()
            .where((month) => month['key'] is String).toList().reversed.toList()
        : <Map<String, dynamic>>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeading(tr('Berichte & Export')),
        Card(
          child: ListTile(
            contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 5),
            leading: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: AppTheme.accentTeal.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(Icons.table_chart_outlined, color: AppTheme.accentTeal),
            ),
            title: Text(tr('Ladehistorie exportieren'),
              style: TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(tr('Alle Ladevorgänge als CSV für Excel')),
            trailing: Icon(Icons.chevron_right, color: AppTheme.textSecondary),
            onTap: _showCsvExport,
          ),
        ),
        if (_data?['mode'] != 'demo')
          Card(
            child: ListTile(
              key: ValueKey('backup-share'),
              contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 5),
              leading: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: AppTheme.accentTeal.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(Icons.backup_outlined, color: AppTheme.accentTeal),
              ),
              title: Text(tr('Datensicherung'),
                style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(tr('Ladehistorie, Messwerte und Rechnungen in einer Datei teilen oder speichern')),
              trailing: Icon(Icons.chevron_right, color: AppTheme.textSecondary),
              onTap: _shareBackup,
            ),
          ),
        for (final year in years)
          Card(
            child: ListTile(
              contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 5),
              leading: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: AppTheme.accentGreen.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(Icons.calendar_month_outlined, color: AppTheme.accentGreen),
              ),
              title: Text(trf('Jahresübersicht {0}', [year]),
                style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(tr('Eine Zeile je Monat, z. B. für Steuer oder Arbeitgeber')),
              trailing: Icon(Icons.chevron_right, color: AppTheme.textSecondary),
              onTap: () => _showMonthlyReport('$year', year: true),
            ),
          ),
        if (months.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(4, 14, 4, 6),
            child: Text(tr('MONATSBERICHTE'),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: AppTheme.textSecondary, letterSpacing: 1.1, fontWeight: FontWeight.w700)),
          ),
        ...months.map((month) {
          final key = month['key'].toString();
          final parts = key.split('-');
          final label = parts.length == 2 ? '${parts[1]}.${parts[0]}' : key;
          final count = month['sessions'] is num ? (month['sessions'] as num).round() : 0;
          final energy = _numberLabel(month['kwh'], digits: 1, suffix: tr(' kWh'));
          final monthTotal = formatNumber(
              amount(month['cost']) + amount(month['home_cost']), 2);
          return Card(
            child: Padding(
              padding: EdgeInsets.fromLTRB(14, 12, 8, 12),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: AppTheme.accentGreen.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Icon(Icons.calendar_month_outlined,
                      color: AppTheme.accentGreen),
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _showMonthlyReport(key),
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(label, style: TextStyle(fontWeight: FontWeight.w700)),
                            SizedBox(height: 3),
                            Text(trf('{0} Ladevorgänge · {1}', [count, energy]),
                              style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                            SizedBox(height: 3),
                            Text(trf('{0} € erfasste Kosten', [monthTotal]),
                              style: TextStyle(fontSize: 12,
                                color: AppTheme.accentGreen, fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Rechnungen als ZIP teilen'),
                    onPressed: () => _shareInvoiceZip(key),
                    icon: Icon(Icons.folder_zip_outlined),
                  ),
                  IconButton(
                    tooltip: tr('Monatsbericht ansehen'),
                    onPressed: () => _showMonthlyReport(key),
                    icon: Icon(Icons.picture_as_pdf_outlined,
                      color: AppTheme.accentTeal),
                  ),
                ],
              ),
            ),
          );
        }),
        if (months.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text(tr('Sobald Monatsdaten vorhanden sind, erscheinen deine Berichte hier.'),
              style: TextStyle(color: AppTheme.textSecondary)),
          )
        else
          Padding(
            padding: EdgeInsets.fromLTRB(4, 4, 4, 0),
            child: Text(tr('Monatsbericht öffnen oder die zugehörigen Rechnungen gesammelt teilen.'),
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
          ),
      ],
    );
  }

  Future<void> _showInvoice(String sessionId, String site) async {
    try {
      final metadata = await _client.invoicePages(sessionId);
      final pages = metadata['pages'] as int;
      final headers = await _client.requestHeaders();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog.fullscreen(
          child: Scaffold(
            appBar: AppBar(
              title: Text(trf('Rechnung · {0}', [site]), maxLines: 1, overflow: TextOverflow.ellipsis),
              leading: IconButton(
                icon: Icon(Icons.close),
                onPressed: () => Navigator.pop(dialogContext),
              ),
              actions: [
                IconButton(
                  key: ValueKey('invoice-share'),
                  icon: Icon(Icons.ios_share),
                  tooltip: tr('Als PDF teilen oder speichern'),
                  onPressed: () => _shareInvoicePdf(sessionId, site),
                ),
              ],
            ),
            body: Column(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Container(
                    width: double.infinity,
                    padding: EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: AppTheme.accentGreen.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(Icons.receipt_long_outlined,
                            color: AppTheme.accentGreen),
                        ),
                        SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(tr('LADERECHNUNG'),
                                style: TextStyle(fontSize: 10, letterSpacing: 1.1,
                                  color: AppTheme.textSecondary, fontWeight: FontWeight.w700)),
                              SizedBox(height: 3),
                              Text(site, maxLines: 1, overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontWeight: FontWeight.w700)),
                            ],
                          ),
                        ),
                        SizedBox(width: 8),
                        Text('${pages} ${pages == 1 ? tr('Seite') : tr('Seiten')}',
                          style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: Zoomable(child: ListView.builder(
                    padding: EdgeInsets.fromLTRB(8, 8, 8, 24),
                    itemCount: pages,
                    itemBuilder: (context, index) => Padding(
                      padding: EdgeInsets.only(bottom: 12),
                      child: FutureBuilder<Uri>(
                        future: _client.invoicePageUri(sessionId, index + 1),
                        builder: (context, uriSnapshot) {
                          if (uriSnapshot.hasError) {
                            return Padding(
                              padding: EdgeInsets.all(24),
                              child: Text(tr('Seite konnte nicht geladen werden.')),
                            );
                          }
                          if (!uriSnapshot.hasData) {
                            return SizedBox(
                              height: 240,
                              child: Center(child: CircularProgressIndicator()),
                            );
                          }
                          return Image.network(
                            uriSnapshot.data.toString(),
                            headers: headers,
                            fit: BoxFit.contain,
                            loadingBuilder: (context, child, progress) => progress == null
                                ? child
                                : SizedBox(
                                    height: 240,
                                    child: Center(child: CircularProgressIndicator()),
                                  ),
                            errorBuilder: (context, error, stack) => Padding(
                              padding: EdgeInsets.all(24),
                              child: Text(tr('PDF-Seite konnte nicht geladen werden.')),
                            ),
                          );
                        },
                      ),
                    ),
                  )),
                ),
              ],
            ),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(error))),
      );
    }
  }

  Widget _statusLine(IconData icon, String label, String value, {Color? color}) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color ?? AppTheme.textSecondary),
          SizedBox(width: 10),
          Expanded(child: Text(label, style: TextStyle(color: AppTheme.textSecondary))),
          Flexible(child: Text(value, textAlign: TextAlign.end,
            style: TextStyle(fontWeight: FontWeight.w600, color: color))),
        ],
      ),
    );
  }

  Widget _vehicleHero(Map<String, dynamic>? status, Map<String, dynamic>? car, [Map<String, dynamic>? vehicle]) {
    final data = status ?? {};
    final route = _map(vehicle?['route']);
    final amps = _map(vehicle?['charging']);
    final routeParts = <String>[
      if (route?['destination'] != null) trf('Unterwegs nach {0}', [route!['destination']]),
      if (route?['arrival_soc'] is num) trf('Ankunft mit {0} %', [formatNumber(route!['arrival_soc'] as num, 0)]),
      if (route?['minutes'] is num) trf('in {0} min', [formatNumber(route!['minutes'] as num, 0)]),
    ];
    final ampParts = <String>[
      if (amps?['current'] is num) trf('{0} A', [formatNumber(amps!['current'] as num, 0)]),
      if (amps?['phases'] is num) (amps!['phases'] as num) > 1 ? tr('3 Phasen') : tr('1 Phase'),
    ];
    final compactCard = MediaQuery.sizeOf(context).width < 390;
    final vehicleName = car?['name']?.toString().trim();
    final vehicleImage = car?['url']?.toString().trim();
    final vehicleLabels = _map(car?['labels']) ?? {};
    final vehicleDetails = [
      vehicleLabels['generation'], vehicleLabels['trim'],
      vehicleLabels['paint'], vehicleLabels['wheel'],
    ].whereType<String>().map((value) => value.trim())
      .where((value) => value.isNotEmpty).toList();
    final soc = data['soc'] is num ? (data['soc'] as num).toDouble() : null;
    final range = data['range'] is num ? (data['range'] as num).round() : null;
    final charging = data['charging'];
    final power = data['power'] is num ? (data['power'] as num).toDouble() : null;
    final rate = data['rate'] is num ? (data['rate'] as num).toDouble() : null;
    final finish = data['finish'];
    final target = data['target'] is num ? (data['target'] as num).round() : null;
    final socSource = data['soc_source']?.toString();
    final asOf = data['as_of']?.toString();
    final level = soc == null ? 0.0 : (soc / 100).clamp(0.0, 1.0).toDouble();
    final readingLabel = socSource == 'last'
        ? tr('LETZTER BEKANNTER STAND')
        : socSource == 'live' ? tr('LIVE-FAHRZEUGDATEN') : tr('AKKUSTAND');
    final readingColor = socSource == 'last'
        ? AppTheme.warning
        : socSource == 'live' ? AppTheme.accentGreen : AppTheme.textSecondary;
    // Kein Ladezustand, solange die Zahlen die zuletzt bekannten sind: Das Auto ist offline (schläft oder
    // hat keinen Empfang), was normal und kein Fehler ist.
    final carOffline = charging == null && socSource == 'last';
    final chargingText = charging == true ? tr('Wird geladen')
        : charging == false ? tr('Lädt derzeit nicht')
        : carOffline ? tr('Auto offline') : tr('Ladestatus nicht verfügbar');
    final chargingColor = charging == true
        ? AppTheme.accentGreen
        : charging == false || carOffline ? AppTheme.textSecondary : AppTheme.warning;

    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.only(top: 4, bottom: 18),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: BorderSide(color: AppTheme.border),
      ),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(compactCard ? 15 : 20, compactCard ? 15 : 19,
          compactCard ? 15 : 20, compactCard ? 14 : 18),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF172B30), Color(0xFF101820), Color(0xFF0D1218)],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: AppTheme.accentTeal.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: AppTheme.accentTeal.withValues(alpha: 0.22)),
                  ),
                  child: Icon(Icons.electric_car_outlined,
                    color: AppTheme.accentTeal, size: 21),
                ),
                SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('FAHRZEUGSTATUS'),
                        style: TextStyle(fontSize: 11, letterSpacing: 1.5,
                          color: AppTheme.textSecondary, fontWeight: FontWeight.w700)),
                      SizedBox(height: 3),
                      Text(vehicleName == null || vehicleName.isEmpty
                          ? tr('Dein Ladecockpit') : vehicleName,
                        maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
                if (charging == true)
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: AppTheme.accentGreen.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppTheme.accentGreen.withValues(alpha: 0.25)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.bolt, color: AppTheme.accentGreen, size: 15),
                        SizedBox(width: 4),
                        Text(tr('LÄDT'), style: TextStyle(fontSize: 10,
                          letterSpacing: 0.8, color: AppTheme.accentGreen,
                          fontWeight: FontWeight.w800)),
                      ],
                    ),
                  ),
              ],
            ),
            if (vehicleImage != null && vehicleImage.isNotEmpty) ...[
              SizedBox(height: 12),
              Container(
                height: compactCard ? 82 : 108,
                width: double.infinity,
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.025),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.045)),
                ),
                child: Image.network(
                  vehicleImage,
                  fit: BoxFit.contain,
                  alignment: Alignment.center,
                  errorBuilder: (context, error, stackTrace) => Center(
                    child: Icon(Icons.directions_car_filled_rounded,
                      size: 42, color: AppTheme.textSecondary),
                  ),
                ),
              ),
            ],
            if (vehicleDetails.isNotEmpty) ...[
              SizedBox(height: 8),
              Text(vehicleDetails.join('  ·  '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 11)),
            ],
            SizedBox(height: compactCard ? 15 : 22),
            LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxWidth < 360;
                final gaugeSize = compact ? 108.0 : 132.0;
                final gaugeGap = compact ? 14.0 : 22.0;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: gaugeSize,
                      height: gaugeSize,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          SizedBox.expand(
                            child: CircularProgressIndicator(
                              value: level,
                              strokeWidth: compact ? 8 : 10,
                              strokeCap: StrokeCap.round,
                              backgroundColor: Colors.white.withValues(alpha: 0.07),
                              valueColor: AlwaysStoppedAnimation<Color>(
                                soc == null ? AppTheme.border : AppTheme.accentGreen,
                              ),
                            ),
                          ),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(soc == null ? '–' : '${soc.round()}%',
                                style: TextStyle(fontSize: compact ? 29 : 34,
                                  height: 1.0, fontWeight: FontWeight.w800,
                                  letterSpacing: -1.2)),
                              SizedBox(height: 5),
                              Text(tr('BATTERIE'),
                                style: TextStyle(fontSize: 9, letterSpacing: 1.2,
                                  color: AppTheme.textSecondary, fontWeight: FontWeight.w700)),
                            ],
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: gaugeGap),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tr('REICHWEITE'),
                            style: TextStyle(fontSize: 10, letterSpacing: 1.3,
                              color: AppTheme.textSecondary, fontWeight: FontWeight.w700)),
                          SizedBox(height: 5),
                          Text(range == null ? '–' : trf('{0} km', [range]),
                            maxLines: 1, softWrap: false,
                            style: TextStyle(fontSize: compact ? 25 : 30,
                              fontWeight: FontWeight.w800, letterSpacing: -1.0)),
                          if (target != null) ...[
                            SizedBox(height: 8),
                            Text(data['target_source'] == 'car'
                                ? trf('Ladelimit {0} % (Auto)', [target])
                                : trf('Ladelimit {0} %', [target]),
                              style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                          ],
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
            SizedBox(height: compactCard ? 14 : 20),
            Container(height: 1, color: AppTheme.border),
            SizedBox(height: compactCard ? 10 : 13),
            Row(
              children: [
                Icon(
                  charging == true ? Icons.ev_station_rounded
                      : carOffline ? Icons.cloud_off_rounded : Icons.power_rounded,
                  color: chargingColor, size: 19),
                SizedBox(width: 9),
                Expanded(
                  child: Text(chargingText,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: chargingColor,
                      fontWeight: FontWeight.w700, fontSize: 13)),
                ),
                if (power != null) ...[
                  SizedBox(width: 8),
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(trf('{0} kW', [formatNumber(power, 1)]),
                      maxLines: 1,
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                  ),
                ],
              ],
            ),
            if (soc != null) ...[
              SizedBox(height: 11),
              Row(
                children: [
                  Icon(socSource == 'last' ? Icons.history_rounded : Icons.sensors_rounded,
                    size: 14, color: readingColor),
                  SizedBox(width: 6),
                  Expanded(child: Text(readingLabel,
                    style: TextStyle(fontSize: 10, letterSpacing: 0.8,
                      color: readingColor, fontWeight: FontWeight.w700))),
                  if (asOf != null)
                    Flexible(
                      child: Text(trf('Stand · {0}', [_dateTimeLabel(asOf)]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: TextStyle(fontSize: 10,
                          color: AppTheme.textSecondary)),
                    ),
                ],
              ),
            ],
            if (charging == true && ampParts.isNotEmpty) ...[
              SizedBox(height: 8),
              Text(ampParts.join(' · '), key: ValueKey('charge-amps'),
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
            ],
            if (route?['destination'] != null) ...[
              SizedBox(height: 11),
              Row(
                key: ValueKey('car-route'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.navigation_rounded, size: 16, color: AppTheme.accentTeal),
                  SizedBox(width: 8),
                  Expanded(child: Text(routeParts.join(' · '),
                    style: TextStyle(fontSize: 13, height: 1.3))),
                ],
              ),
            ],
            if (charging == true && (rate != null || finish is String)) ...[
              SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: AppTheme.accentGreen.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppTheme.accentGreen.withValues(alpha: 0.18)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.timelapse_rounded,
                      color: AppTheme.accentGreen, size: 19),
                    SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (finish is String)
                            Text(trf('Voraussichtlich fertig · {0}', [_dateTimeLabel(finish)]),
                              style: TextStyle(fontSize: 12,
                                fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
                          if (rate != null) ...[
                            if (finish is String) SizedBox(height: 3),
                            Text(trf('Ladegeschwindigkeit · {0} % pro Stunde', [formatNumber(rate, 1)]),
                              style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _connectionStatus() {
    final setup = _map(_data?['setup']) ?? {};
    final sync = _map(_data?['sync']) ?? {};
    final teslaConfigured = setup['tesla_configured'] == true;
    final teslaConnected = setup['tesla_connected'] == true;
    final teslaError = setup['tesla_auth_error']?.toString();
    final haConfigured = setup['ha_configured'] == true;
    final haOk = setup['ha_ok'] == true;
    final haError = setup['ha_error']?.toString();
    final syncError = sync['error']?.toString();
    final problem = sync['problem']?.toString();
    final vehicleStatus = _map(_data?['status']) ?? {};
    final socSource = vehicleStatus['soc_source']?.toString();
    final hasVehicleReading = vehicleStatus['soc'] is num;
    final vehicleDataLabel = !hasVehicleReading
        ? tr('Keine Fahrzeugdaten')
        : socSource == 'live' ? tr('Fahrzeugdaten live') : tr('Letzter Stand');
    final vehicleDataColor = !hasVehicleReading
        ? AppTheme.textSecondary
        : socSource == 'live' ? AppTheme.accentGreen : AppTheme.warning;
    final hasTeslaError = teslaError != null && teslaError.isNotEmpty;
    final hasSyncError = syncError != null && syncError.isNotEmpty;

    final teslaLabel = !teslaConfigured
        ? tr('Einrichtung fehlt')
        : teslaConnected ? tr('Verbunden') : tr('Nicht verbunden');
    final teslaColor = teslaConnected ? AppTheme.accentGreen : AppTheme.warning;
    final teslaHint = !teslaConfigured
        ? tr('Tesla-Zugang muss zuerst auf dem Ladecockpit-Server eingerichtet werden.')
        : !teslaConnected && !hasTeslaError
            ? tr('Der Tesla-Zugang ist eingerichtet, aktuell besteht aber keine Verbindung.')
            : null;
    final haLabel = !haConfigured
        ? tr('Nicht eingerichtet · optional')
        : haOk ? tr('Verbunden') : tr('Nicht erreichbar');
    final haHint = haConfigured && !haOk && (haError == null || haError.isEmpty)
        ? tr('Home Assistant ist eingerichtet, antwortet aktuell aber nicht.')
        : null;
    final haColor = !haConfigured || haOk ? AppTheme.accentGreen : AppTheme.warning;
    final hasProblem = !teslaConnected || (haConfigured && !haOk) ||
        hasTeslaError || hasSyncError;
    final summaryColor = hasProblem ? AppTheme.warning : AppTheme.accentGreen;
    final summaryLabel = hasProblem ? tr('Verbindung prüfen') : tr('Alles verbunden');

    return Card(
      margin: EdgeInsets.only(bottom: 14),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: PageStorageKey<String>('connections'),
          initiallyExpanded: false,
          tilePadding: EdgeInsets.symmetric(horizontal: 16, vertical: 2),
          childrenPadding: EdgeInsets.fromLTRB(16, 0, 16, 14),
          leading: Icon(
            hasProblem ? Icons.cloud_off_outlined : Icons.cloud_done_outlined,
            color: summaryColor,
          ),
          title: Text(tr('Verbindungen'),
            style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Row(
            children: [
              Container(width: 7, height: 7, decoration: BoxDecoration(
                color: summaryColor, shape: BoxShape.circle)),
              SizedBox(width: 7),
              Expanded(child: Text(summaryLabel,
                style: TextStyle(color: summaryColor, fontSize: 12))),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: vehicleDataColor.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(vehicleDataLabel,
                  style: TextStyle(color: vehicleDataColor, fontSize: 10,
                    fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          children: [
            Row(
              children: [
                Expanded(child: _statusLine(
                  teslaConnected ? Icons.check_circle : Icons.cloud_off,
                  tr('Tesla'), teslaLabel, color: teslaColor)),
                IconButton(
                  tooltip: tr('Status aktualisieren'),
                  visualDensity: VisualDensity.compact,
                  onPressed: _loading ? null : _load,
                  icon: Icon(Icons.refresh, size: 19),
                ),
              ],
            ),
            // Fahrzeugdaten-Frische steht bereits kompakt in der Zusammenfassung
            // und im Fahrzeug-Header; hier bleiben nur Verbindungsdetails.
            if (teslaHint != null)
              Padding(
                padding: EdgeInsets.only(left: 28, bottom: 5),
                child: Text(teslaHint,
                  style: TextStyle(color: AppTheme.textSecondary, fontSize: 11, height: 1.35)),
              ),
            if (hasTeslaError)
              Padding(
                padding: EdgeInsets.only(left: 28, bottom: 5),
                child: Text(trf('Tesla-Fehler: {0}', [teslaError]),
                  style: TextStyle(color: AppTheme.warning, fontSize: 12, height: 1.35)),
              ),
            _statusLine(
              !haConfigured || haOk ? Icons.home_outlined : Icons.warning_amber_rounded,
              tr('Home Assistant'), haLabel, color: haColor),
            if (haHint != null)
              Padding(
                padding: EdgeInsets.only(left: 28, bottom: 5),
                child: Text(haHint,
                  style: TextStyle(color: AppTheme.textSecondary, fontSize: 11, height: 1.35)),
              ),
            if (haConfigured && !haOk && haError != null && haError.isNotEmpty)
              Padding(
                padding: EdgeInsets.only(left: 28, bottom: 5),
                child: Text(trf('Home-Assistant-Fehler: {0}', [haError]),
                  style: TextStyle(color: AppTheme.warning, fontSize: 12, height: 1.35)),
              ),
            Divider(height: 18),
            _statusLine(Icons.history, tr('Letzte Synchronisation'), _dateTimeLabel(sync['last'])),
            _statusLine(Icons.download_done,
              tr('Letzter erfolgreicher App-Abruf'), _fetchTimeLabel(_lastSuccessfulFetch)),
            if (sync['next'] != null)
              _statusLine(Icons.schedule, tr('Nächste Synchronisation'), _dateTimeLabel(sync['next'])),
            if (hasSyncError)
              Padding(
                padding: EdgeInsets.only(top: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.error_outline, color: AppTheme.warning, size: 18),
                    SizedBox(width: 8),
                    Expanded(child: Text(syncError,
                      style: TextStyle(color: AppTheme.warning, fontSize: 12))),
                  ],
                ),
              ),
            if (!hasSyncError && problem != null && problem.isNotEmpty && problem != 'None')
              Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(trf('Hinweis: {0}', [problem]),
                  style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _sectionHeading(String title, {IconData? icon, String? trailing}) {
    return Padding(
      padding: EdgeInsets.fromLTRB(4, 22, 4, 8),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, color: AppTheme.accentGreen, size: 19),
            SizedBox(width: 8),
          ],
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold)),
            ),
          ),
          if (trailing != null)
            Text(trailing,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: AppTheme.textSecondary)),
        ],
      ),
    );
  }

  Widget _tabIntro(String eyebrow, String title, String description, IconData icon) {
    return Padding(
      padding: EdgeInsets.fromLTRB(2, 10, 2, 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppTheme.accentGreen.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(icon, color: AppTheme.accentGreen, size: 21),
          ),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(eyebrow.toUpperCase(),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppTheme.accentGreen,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2,
                  )),
                SizedBox(height: 3),
                Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                )),
                SizedBox(height: 3),
                Text(description, style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppTheme.textSecondary,
                  height: 1.35,
                )),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _loadStatePanel({
    required IconData icon,
    required String title,
    required String message,
    required Color color,
    Widget? action,
  }) {
    return Card(
      margin: EdgeInsets.only(top: 12, bottom: 14),
      child: Padding(
        padding: EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            SizedBox(height: 13),
            Text(title, style: TextStyle(
              fontSize: 16, fontWeight: FontWeight.w700)),
            SizedBox(height: 5),
            Text(message, style: TextStyle(
              color: AppTheme.textSecondary, height: 1.4)),
            if (action != null) ...[
              SizedBox(height: 14),
              action,
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final month = _map(_data?['month']);
    final last = _map(_data?['last_charge']);
    final totals = _map(_data?['totals']);
    final forecast = _map(_data?['forecast']);
    final car = _map(_data?['car']);
    final carLabels = _map(car?['labels']);
    final vehicleInfo = <String, dynamic>{
      'model': car?['name'],
      'generation': carLabels?['generation'],
      'trim': carLabels?['trim'],
      'paint': carLabels?['paint'],
      'wheels': carLabels?['wheel'],
    };
    String? money(dynamic value) => value is num ? '${formatNumber(value, 2)} €' : null;
    String? count(dynamic value, String unit) =>
        value is num ? '${formatNumber(value, 0)} $unit' : null;
    final overviewMetrics = <Widget>[
      if (month?['sessions'] != null || month?['count'] != null)
        _metric(tr('Ladevorgänge diesen Monat'),
          month?['sessions'] ?? month?['count']),
      if (month?['total_cost'] != null || month?['cost'] != null)
        _metric(tr('Gesamtkosten diesen Monat'),
          month?['total_cost'] ?? month?['cost'], suffix: ' €', digits: 2),
      if (month?['kwh'] != null)
        _metric(tr('Unterwegs geladen'), month?['kwh'], suffix: tr(' kWh')),
      if (month?['avg_price'] != null)
        _metric(tr('Ø Preis unterwegs'), month?['avg_price'], suffix: tr(' €/kWh'), digits: 2),
    ];
    const tabTitles = ['Cockpit', 'Ladevorgänge', 'Auswertungen'];

    // Zurück-Taste: erst zum Cockpit, dann wie gewohnt aus der App.
    return PopScope(
      canPop: _selectedTab == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _selectedTab = 0);
      },
      child: Scaffold(
        appBar: AppBar(
          // Im Cockpit stehen App-Name und Untertitel, damit man sieht, für welche Autos
          // die App gedacht ist. „Tesla“ nur als Kompatibilitätshinweis im Untertitel,
          // nie im Namen (Fleet-API-Vereinbarung § 7 und § 14.4).
          title: _selectedTab == 0
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(tr('Ladecockpit'), style: TextStyle(fontWeight: FontWeight.bold)),
                    Text(tr('Ladekosten und Rechnungen für Tesla Model S, 3, X und Y'),
                      maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                  ],
                )
              : Text(tr(tabTitles[_selectedTab]),
                  style: TextStyle(fontWeight: FontWeight.bold)),
          actions: [
            IconButton(
              onPressed: _loading ? null : _load,
              tooltip: _loading ? tr('Wird aktualisiert') : tr('Aktualisieren'),
              icon: _loading
                  ? SizedBox(
                      width: 19,
                      height: 19,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(Icons.refresh),
            ),
            IconButton(onPressed: _settings, tooltip: tr('Verbindung'),
              icon: Icon(Icons.settings_outlined)),
          ],
        ),
        body: ColoredBox(
          color: AppTheme.background,
          child: RefreshIndicator(
            onRefresh: _load,
            child: ListView(
            key: PageStorageKey('ladecockpit-tab-$_selectedTab'),
            physics: AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              if (_data != null)
                Padding(
                  padding: EdgeInsets.fromLTRB(4, 0, 4, 10),
                  child: Row(
                    children: [
                      if (_loading) ...[
                        SizedBox(
                          width: 13,
                          height: 13,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        SizedBox(width: 8),
                        Text(tr('Daten werden aktualisiert'),
                          style: TextStyle(color: AppTheme.accentTeal, fontSize: 11,
                            fontWeight: FontWeight.w600)),
                      ] else ...[
                        Icon(_fromCache ? Icons.history_rounded : Icons.check_circle_outline,
                          color: _fromCache ? AppTheme.warning : AppTheme.accentGreen, size: 14),
                        SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _lastSuccessfulFetch == null
                                ? tr('Daten geladen')
                                : _fromCache
                                    ? trf('Letzter Stand · {0}', [_fetchTimeLabel(_lastSuccessfulFetch)])
                                    : trf('Aktualisiert · {0}', [_fetchTimeLabel(_lastSuccessfulFetch)]),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: AppTheme.textSecondary, fontSize: 11),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              if (_error != null)
                _loadStatePanel(
                  icon: Icons.cloud_off_rounded,
                  title: _data == null ? tr('Verbindung nicht möglich')
                      : _fromCache ? tr('Keine Verbindung zum Server') : tr('Aktualisierung fehlgeschlagen'),
                  message: _data == null
                      ? _error!
                      : _fromCache
                          ? trf('Du siehst den letzten Stand, den dein Handy gespeichert hat. {0}', [_error])
                          : trf('Die zuletzt geladenen Daten bleiben sichtbar. {0}', [_error]),
                  color: AppTheme.warning,
                  action: Wrap(spacing: 8, runSpacing: 8, children: [
                    FilledButton.icon(
                      onPressed: _loading ? null : _load,
                      icon: Icon(Icons.refresh),
                      label: Text(tr('Erneut versuchen')),
                    ),
                    if (_data == null)
                      OutlinedButton.icon(
                        onPressed: _settings,
                        icon: Icon(Icons.settings_outlined),
                        label: Text(tr('Verbindung einrichten')),
                      ),
                  ]),
                ),
              if (_data == null && _loading && _error == null)
                _loadStatePanel(
                  icon: Icons.electric_car_rounded,
                  title: tr('Lade dein Cockpit'),
                  message: tr('Fahrzeug- und Ladedaten werden sicher vom Server abgerufen.'),
                  color: AppTheme.accentGreen,
                  action: LinearProgressIndicator(minHeight: 3),
                ),
              if (_data != null && _selectedTab == 0) ...[
                _vehicleHero(_map(_data?['status']), _map(_data?['car']), _map(_data?['vehicle'])),
                _connectionStatus(),
                _setupCheck(_map(_data?['setup'])),
                Padding(
                  padding: EdgeInsets.fromLTRB(4, 2, 4, 9),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('MONATSÜBERBLICK'),
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppTheme.accentGreen,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.2)),
                      SizedBox(height: 3),
                      Text(tr('Ladeaktivität und Kosten auf einen Blick'),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppTheme.textSecondary)),
                    ],
                  ),
                ),
                if (overviewMetrics.isNotEmpty)
                  // Große Systemschrift: eine Kachel je Zeile, höher, damit nichts abgeschnitten wird.
                  Builder(builder: (context) {
                    final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
                    final large = scale > 1.3;
                    return GridView.count(
                      crossAxisCount: large ? 1 : 2,
                      shrinkWrap: true,
                      physics: NeverScrollableScrollPhysics(),
                      crossAxisSpacing: 9,
                      mainAxisSpacing: 9,
                      childAspectRatio: large ? (3.6 / scale).clamp(1.4, 3.6).toDouble() : 1.85,
                      children: overviewMetrics,
                    );
                  })
                else
                  Card(
                    child: Padding(
                      padding: EdgeInsets.all(14),
                      child: Text(tr('Für diesen Monat liegen noch keine Kennzahlen vor.'),
                        style: TextStyle(color: AppTheme.textSecondary)),
                    ),
                  ),
                _homeChargingSummary(_map(month?['home'])),
                _fuelCompare(_map(_data?['compare']), month),
                _section('Letzter Ladevorgang', last,
                  keys: ['site', 'network', 'operator', 'start', 'end', 'duration_min',
                    'kwh', 'price', 'cost', 'idle', 'credit', 'avg_kw'],
                  summary: _summaryLine([
                    last?['place'] ?? last?['site'], _shortDateLabel(last?['start']), money(last?['cost']),
                  ])),
                _section('Gesamt', totals,
                  keys: ['sessions', 'kwh', 'cost', 'charge_cost', 'idle', 'credit',
                    'avg_price', 'distance', 'per_100', 'kwh_per_100', 'since', 'distance_since'],
                  summary: _summaryLine([
                    count(totals?['sessions'], tr('Ladevorgänge')),
                    totals?['kwh'] is num ? trf('{0} kWh', [formatNumber(totals?['kwh'] as num, 1)]) : null,
                    money(totals?['cost']),
                  ])),
                _section('Ladeprognose', forecast,
                  keys: ['text', 'days_to_floor', 'rate_pct_day', 'dist_day'],
                  summary: _summaryLine([forecast?['text']])),
                _section('Fahrzeug', vehicleInfo,
                  summary: _summaryLine([car?['name'], carLabels?['paint'], carLabels?['wheel']])),
                SizedBox(height: 12),
                Text(tr('Die Daten kommen direkt von deinem eigenen Ladecockpit.'),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppTheme.textSecondary)),
              ],
              if (_data != null && _selectedTab == 1) ...[
                _tabIntro(
                  tr('Ladeaktivität'),
                  tr('Deine Ladevorgänge'),
                  tr('Finde frühere Ladungen und filtere nach Zeitraum, Ladenetz oder Standort.'),
                  Icons.ev_station_rounded,
                ),
                _sessions(_data?['sessions']),
                if (_data?['sessions'] is! List || (_data?['sessions'] as List).isEmpty)
                  _loadStatePanel(
                    icon: Icons.history_rounded,
                    title: tr('Noch keine Ladevorgänge'),
                    message: tr('Sobald dein Ladecockpit Ladevorgänge erfasst hat, erscheinen sie hier.'),
                    color: AppTheme.textSecondary,
                  ),
              ],
              if (_data != null && _selectedTab == 2) ...[
                _tabIntro(
                  tr('Kosten & Überblick'),
                  tr('Deine Auswertungen'),
                  tr('Behalte Ladepreise, Kostenentwicklung und deine Monatsberichte im Blick.'),
                  Icons.insights_rounded,
                ),
                _insightCards(_data?['insights']),
                _priceRadar(_data?['slots'], _data?['sites'], _data?['tariffs'], _data?['site_radar']),
                _costDevelopment(_data?['monthly']),
                _per100Chart(_data?['monthly']),
                _standby(_data?['standby']),
                _exports(_data?['monthly'], _data?['years']),
              ],
              if (_data == null && !_loading && _error == null)
                _loadStatePanel(
                  icon: Icons.directions_car_outlined,
                  title: tr('Noch nicht verbunden'),
                  message: tr('Richte die Verbindung zu deinem Ladecockpit ein, um Fahrzeugstatus, Ladevorgänge und Kosten hier zu sehen.'),
                  color: AppTheme.textSecondary,
                  action: OutlinedButton.icon(
                    onPressed: _settings,
                    icon: Icon(Icons.settings_outlined),
                    label: Text(tr('Verbindung einrichten')),
                  ),
                ),
            ],
            ),
          ),
        ),
        bottomNavigationBar: NavigationBar(
          height: 72,
          elevation: 8,
          backgroundColor: AppTheme.surface,
          indicatorColor: AppTheme.accentGreen.withValues(alpha: 0.16),
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          selectedIndex: _selectedTab,
          onDestinationSelected: (index) => setState(() => _selectedTab = index),
          destinations: [
            NavigationDestination(
              icon: Icon(Icons.directions_car_outlined),
              selectedIcon: Icon(Icons.directions_car),
              label: tr('Cockpit'),
            ),
            NavigationDestination(
              icon: Icon(Icons.ev_station_outlined),
              selectedIcon: Icon(Icons.ev_station),
              label: tr('Ladevorgänge'),
            ),
            NavigationDestination(
              icon: Icon(Icons.insights_outlined),
              selectedIcon: Icon(Icons.insights),
              label: tr('Auswertung'),
            ),
          ],
        ),
      ),
    );
  }
}
