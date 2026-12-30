// Die Texte werden zur Laufzeit nachgeschlagen (tr), Widgets mit ihnen können also nicht const sein.
// ignore_for_file: prefer_const_constructors, prefer_const_literals_to_create_immutables, prefer_const_declarations, unnecessary_brace_in_string_interps
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart' show XTypeGroup, openFile;
import 'package:flutter/services.dart' show Clipboard;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
export 'document_response.dart' show CockpitException;
export 'cockpit_client.dart';
import 'cockpit_client.dart';
import 'app_lock.dart';
import 'charge_curve.dart';
import 'zoomable.dart';
import 'dashboard_cache.dart';
import 'format.dart';
import 'home_widget_bridge.dart';
import 'l10n.dart';
import 'phone_client.dart';
import 'phone_dashboard.dart' show monthLabel;
import 'phone_notices.dart';
import 'tesla_direct.dart' show LoopbackReceiver, isLoopbackRedirect;
import 'tesla_direct_page.dart';
import 'theme/app_theme.dart';
import 'theme/look_store.dart';
import 'update_check.dart';

part 'dashboard_common.dart';
part 'dashboard_settings.dart';
part 'dashboard_cockpit.dart';
part 'dashboard_sessions.dart';
part 'dashboard_analysis.dart';
part 'dashboard_statistics.dart';
part 'dashboard_exports.dart';

Future<void> main() async {
  // Bis der Server geantwortet hat, spricht die App die Sprache des Handys.
  appLanguage = languageFrom(Platform.localeName) ?? 'en';
  WidgetsFlutterBinding.ensureInitialized();
  // Das zuletzt gewählte Design gleich beim Start, damit nicht kurz das andere aufblitzt.
  final look = await LookStore().read();
  if (look != null) AppTheme.look.value = look;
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
    // Klassisch oder dynamisch, wie in der Web-App; gewählt in den Einstellungen.
    return ValueListenableBuilder<String>(
      valueListenable: AppTheme.look,
      builder: (context, look, _) => MaterialApp(
        title: tr('Ladecockpit'),
        debugShowCheckedModeBanner: false,
        theme: AppTheme.themeFor(look, Brightness.light),
        darkTheme: AppTheme.themeFor(look, Brightness.dark),
        builder: (context, child) {
          // Die Bildschirme lesen ihre Farben aus AppTheme. Wechselt das System zwischen hell und
          // dunkel oder das Design, werden sie mit den neuen Farben neu aufgebaut.
          final brightness = Theme.of(context).brightness;
          AppTheme.use(brightness);
          return AppLockGate(
            child: KeyedSubtree(
              key: ValueKey('$look-$brightness'),
              child: child ?? SizedBox.shrink(),
            ),
          );
        },
        home: DashboardPage(),
      ),
    );
  }
}

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key, this.client, this.updates, this.cache, this.lock, this.notices, this.pickBackup});

  /// Für Tests austauschbar; die App nutzt die Standards.
  final CockpitClient? client;
  final UpdateChecker? updates;
  final DashboardCache? cache;
  final AppLock? lock;
  final PhoneNotices? notices;
  final Future<XFile?> Function()? pickBackup;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> with WidgetsBindingObserver {
  late final CockpitClient _server = widget.client ?? CockpitClient();
  // Der Server oder, im Modus „Nur Handy“, das Handy selbst (phone_client.dart).
  late CockpitClient _client = _server;
  PhoneCockpitClient? _phone;
  final AppMode _mode = AppMode();
  late final UpdateChecker _updates = widget.updates ?? UpdateChecker();
  late final DashboardCache _cache = widget.cache ?? DashboardCache();
  late final AppLock _lock = widget.lock ?? AppLock();
  late final PhoneNotices _notices = widget.notices ?? PhoneNotices();
  // True, solange die Zahlen auf dem Bildschirm aus der eigenen Kopie des Handys stammen.
  bool _fromCache = false;
  Map<String, dynamic>? _data;
  String? _error;
  bool _loading = false;
  bool _silentLoading = false;
  // True, solange eine Sicherung hochgeladen und eingespielt wird.
  bool _restoring = false;
  int _selectedTab = 0;
  String _statisticsRange = 'all';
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
    _notices.listen(_openTarget);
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

  /// Öffnet, worum es in der angetippten Mitteilung geht. Einen ausgeblendeten Tab fängt build ab.
  Future<void> _openTarget(String target) async {
    if (!mounted) return;
    // Ein offener Dialog oder eine Unterseite läge sonst über dem Ziel.
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() => _selectedTab = switch (target) {
          'sessions' => 1,
          'month' => 2,
          'standby' || 'year' => 3,
          _ => 0,
        });
    if (target != 'standby') return;
    await WidgetsBinding.instance.endOfFrame;
    final standby = _standbyKey.currentContext;
    if (standby != null && standby.mounted) await Scrollable.ensureVisible(standby);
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
      if (widget.client == null) {
        _client = await _mode.isPhone ? (_phone ??= PhoneCockpitClient()) : _server;
      }
      final client = _client;
      // Ein Ziehen zum Aktualisieren fragt im Modus „Nur Handy“ gleich bei Tesla nach.
      if (!silent && client is PhoneCockpitClient) client.wantFresh = true;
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
      unawaited(HomeWidgetBridge.update(data, now));
      // Das Design ist eine Einstellung des Servers, damit Web-App und Handy gleich aussehen.
      // Im Modus „Nur Handy“ gilt die Wahl auf dem Handy.
      if (client is! PhoneCockpitClient && data.containsKey('look')) _showLook(data['look']);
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

  /// Wechselt das Design. Die Bildschirme werden dafür mit den neuen Farben neu aufgebaut.
  void _showLook(Object? look) {
    final next = normalizeLook(look);
    if (next == AppTheme.look.value) return;
    AppTheme.look.value = next;
    unawaited(LookStore().write(next));
  }

  /// setState für die Teile in den anderen Dateien (setState ist nur in der Klasse selbst erlaubt).
  void _update(VoidCallback fn) => setState(fn);

  @override
  Widget build(BuildContext context) {
    final costs = _areaOn('costs');
    final tabs = _visibleTabs();
    // Ein ausgeblendeter Tab (Bereiche gewählt): zurück ins Cockpit.
    if (!tabs.contains(_selectedTab)) _selectedTab = 0;
    final month = _map(_data?['month']);
    final last = _map(_data?['last_charge']);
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
    const tabTitles = ['Cockpit', 'Ladevorgänge', 'Auswertungen', 'Statistiken'];
    final setupInfo = _map(_data?['setup']) ?? {};
    final syncInfo = _map(_data?['sync']) ?? {};
    final connectionTrouble = _fromCache || _error != null ||
        (setupInfo['tesla_configured'] == true && setupInfo['tesla_connected'] != true) ||
        setupInfo['tesla_auth_error'] != null || setupInfo['ha_error'] != null ||
        syncInfo['error'] != null || syncInfo['problem'] != null;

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
            if (_data?['areas'] is Map)
              IconButton(
                key: ValueKey('areas-edit'),
                onPressed: _editAreas,
                tooltip: tr('Bereiche'),
                icon: Icon(Icons.dashboard_customize_outlined)),
            IconButton(onPressed: _settings, tooltip: tr('Verbindung'),
              icon: Icon(Icons.settings_outlined)),
          ],
        ),
        body: ColoredBox(
          color: AppTheme.background,
          // Wischen nach links oder rechts wechselt den Tab, wie ein Tipp auf die Leiste unten.
          // Waagrecht scrollende Diagramme und Tabellen bekommen ihre Wischer zuerst.
          child: GestureDetector(
            key: ValueKey('tab-swipe'),
            behavior: HitTestBehavior.translucent,
            onHorizontalDragEnd: (details) {
              final velocity = details.primaryVelocity ?? 0;
              if (velocity.abs() < 300) return;
              final at = tabs.indexOf(_selectedTab);
              final next = tabs[(at + (velocity < 0 ? 1 : -1)).clamp(0, tabs.length - 1)];
              if (next != _selectedTab) setState(() => _selectedTab = next);
            },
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
                          style: TextStyle(color: AppTheme.accentTeal, fontSize: 12,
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
                            style: TextStyle(color: AppTheme.textSecondary, fontSize: 12),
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
                _vehicleAlerts(_data?['insights']),
                // Der Verbindungsstand steht oben nur, wenn etwas nicht stimmt; sonst unten.
                if (connectionTrouble) _connectionStatus(),
                _setupCheck(_map(_data?['setup'])),
                if (costs) ...[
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
                  _section('Letzter Ladevorgang', last,
                    keys: ['site', 'network', 'operator', 'start', 'end', 'duration_min',
                      'kwh', 'price', 'cost', 'idle', 'credit', 'avg_kw'],
                    summary: _summaryLine([
                      last?['place'] ?? last?['site'], _shortDateLabel(last?['start']), money(last?['cost']),
                    ])),
                ],
                // Langfristige Gesamtsummen und Effizienzwerte gehören in
                // Auswertung/Statistiken, nicht in das Live-Cockpit.
                _section('Ladeprognose', forecast,
                  keys: ['text', 'days_to_floor', 'rate_pct_day', 'dist_day'],
                  summary: _summaryLine([forecast?['text']])),
                if (_map(_data?['calendar']) != null) _calendarTrips(_map(_data?['calendar'])!),
                _section('Fahrzeug', vehicleInfo,
                  summary: _summaryLine([car?['name'], carLabels?['paint'], carLabels?['wheel']])),
                if (!connectionTrouble) _connectionStatus(),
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
                // Ohne Kosten gibt es keine Auswertung; die Exporte (CSV, Fahrtenbuch, Sicherung) stehen dann hier.
                if (!costs) _exports(_data?['monthly'], _data?['years']),
              ],
              if (_data != null && _selectedTab == 2) ...[
                _tabIntro(
                  tr('Kosten & Überblick'),
                  tr('Deine Auswertungen'),
                  tr('Behalte Ladepreise, Kostenentwicklung und deine Monatsberichte im Blick.'),
                  Icons.insights_rounded,
                ),
                _fuelCompare(_map(_data?['compare']), month),
                _insightCards(_data?['insights']),
                _priceRadar(_data?['slots'], _data?['sites'], _data?['tariffs'], _data?['site_radar']),
                _costDevelopment(_data?['monthly']),
                _per100Chart(_data?['monthly']),
                _exports(_data?['monthly'], _data?['years']),
              ],
              if (_data != null && _selectedTab == 3) ...[
                _statisticsTab(_data!),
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
        ),
        bottomNavigationBar: NavigationBar(
          height: 72,
          elevation: 8,
          backgroundColor: AppTheme.surface,
          indicatorColor: AppTheme.accentGreen.withValues(alpha: 0.16),
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          selectedIndex: tabs.indexOf(_selectedTab),
          onDestinationSelected: (index) => setState(() => _selectedTab = tabs[index]),
          destinations: [
            for (final (tab, destination) in <(int, NavigationDestination)>[
              (0, NavigationDestination(
                icon: Icon(Icons.directions_car_outlined),
                selectedIcon: Icon(Icons.directions_car),
                label: tr('Cockpit'),
              )),
              (1, NavigationDestination(
                icon: Icon(Icons.ev_station_outlined),
                selectedIcon: Icon(Icons.ev_station),
                label: tr('Ladevorgänge'),
              )),
              (2, NavigationDestination(
                icon: Icon(Icons.insights_outlined),
                selectedIcon: Icon(Icons.insights),
                label: tr('Auswertung'),
              )),
              (3, NavigationDestination(
                icon: Icon(Icons.query_stats_outlined),
                selectedIcon: Icon(Icons.query_stats),
                label: tr('Statistiken'),
              )),
            ])
              if (tabs.contains(tab)) destination,
          ],
        ),
      ),
    );
  }
}
