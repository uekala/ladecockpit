// Die Texte werden zur Laufzeit nachgeschlagen (tr), Widgets mit ihnen können also nicht const sein.
// ignore_for_file: prefer_const_constructors, prefer_const_literals_to_create_immutables, prefer_const_declarations, unnecessary_brace_in_string_interps
part of 'main.dart';

// Tab „Cockpit“: Auto und Akku, Kennzahlen, Tipps und Einrichtungsprüfung.

extension _DashboardCockpit on _DashboardPageState {
  Widget _vehicleAlerts(dynamic raw) {
    final alerts = raw is List
        ? raw.whereType<Map<String, dynamic>>()
            .where((item) => const {'car_stale', 'route', 'tires', 'nearby'}.contains(item['kind']) &&
                (item['text']?.toString() ?? '').isNotEmpty)
            .toList()
        : <Map<String, dynamic>>[];
    if (alerts.isEmpty) return SizedBox.shrink();
    IconData iconFor(String kind) => switch (kind) {
      'route' => Icons.navigation_outlined,
      'tires' => Icons.tire_repair,
      'nearby' => Icons.ev_station_outlined,
      _ => Icons.sync_problem,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeading(tr('Fahrzeughinweise'), icon: Icons.notifications_active_outlined),
        for (final alert in alerts)
          Card(
            child: Padding(
              padding: EdgeInsets.all(13),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(iconFor(alert['kind']?.toString() ?? ''),
                    color: alert['kind'] == 'nearby' ? AppTheme.accentGreen : AppTheme.warning),
                  SizedBox(width: 10),
                  Expanded(child: Text(alert['text'].toString(), style: TextStyle(height: 1.35))),
                  if (alert['kind'] == 'nearby')
                    IconButton(
                      key: ValueKey('nearby-refresh'),
                      tooltip: tr('Freie Plätze aktualisieren'),
                      visualDensity: VisualDensity.compact,
                      onPressed: _refreshNearby,
                      icon: Icon(Icons.refresh, size: 20),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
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
                      fontSize: 12,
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
                  color: AppTheme.textSecondary, fontSize: 12)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Das Ladefenster einstellen: Untergrenze und Ladelimit, im Winter auf Wunsch anders. Der Server speichert es.
  Future<void> _editChargeWindow(Map<String, dynamic> window) async {
    int saved(String key, int fallback) => window[key] is num ? (window[key] as num).round() : fallback;
    final floor = TextEditingController(text: '${saved('floor', 10)}');
    final target = TextEditingController(text: '${saved('target', 80)}');
    final floorWinter = TextEditingController(
        text: '${saved('floor_winter', (saved('floor', 10) + 5).clamp(0, 50).toInt())}');
    final targetWinter = TextEditingController(
        text: '${saved('target_winter', (saved('target', 80) + 5).clamp(50, 100).toInt())}');
    var seasonal = window['floor_winter'] is num || window['target_winter'] is num;
    final savedMonths = window['winter_months']?.toString() ?? '11-3';
    final span = RegExp(r'^\s*(\d{1,2})\s*-\s*(\d{1,2})\s*$').firstMatch(savedMonths);
    var from = span == null ? 11 : int.parse(span.group(1)!).clamp(1, 12).toInt();
    var to = span == null ? 3 : int.parse(span.group(2)!).clamp(1, 12).toInt();
    var monthsTouched = false;
    final carAvailable = window['car_available'] == true;
    var toCar = window['to_car'] == true;
    final monthNames = ['Januar', 'Februar', 'März', 'April', 'Mai', 'Juni',
      'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember'];
    int? percent(TextEditingController controller, int low, int high) {
      final value = int.tryParse(controller.text.trim());
      return value != null && value >= low && value <= high ? value : null;
    }

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          Widget field(String key, String label, TextEditingController controller, int low, int high) => Expanded(
            child: TextField(
              key: ValueKey(key),
              controller: controller,
              keyboardType: TextInputType.number,
              onChanged: (_) => setDialogState(() {}),
              decoration: InputDecoration(
                labelText: label,
                suffixText: '%',
                errorText: percent(controller, low, high) == null ? '$low–$high' : null,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          );
          Widget month(String key, String label, int value, void Function(int) onPicked) => Expanded(
            child: DropdownButtonFormField<int>(
              key: ValueKey(key),
              initialValue: value,
              isExpanded: true,
              decoration: InputDecoration(labelText: label),
              items: [
                for (var index = 0; index < 12; index++)
                  DropdownMenuItem(value: index + 1, child: Text(tr(monthNames[index]))),
              ],
              onChanged: (picked) => setDialogState(() {
                onPicked(picked ?? value);
                monthsTouched = true;
              }),
            ),
          );
          final valid = percent(floor, 0, 50) != null && percent(target, 50, 100) != null &&
              (!seasonal || (percent(floorWinter, 0, 50) != null && percent(targetWinter, 50, 100) != null));
          return AlertDialog(
            title: Text(tr('Ladefenster')),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('Unter der Untergrenze meldet Ladecockpit „Bald laden“. In der Anzeige hat das im Auto eingestellte Ladelimit Vorrang.'),
                    style: TextStyle(fontSize: 12, height: 1.35, color: AppTheme.textSecondary)),
                  SizedBox(height: 14),
                  Text(seasonal ? tr('Sommer') : tr('Ganzes Jahr'),
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      field('window-floor', tr('Untergrenze'), floor, 0, 50),
                      SizedBox(width: 12),
                      field('window-target', tr('Ladelimit'), target, 50, 100),
                    ],
                  ),
                  SwitchListTile(
                    key: ValueKey('window-seasonal'),
                    contentPadding: EdgeInsets.zero,
                    value: seasonal,
                    onChanged: (value) => setDialogState(() => seasonal = value),
                    title: Text(tr('Im Winter ein anderes Fenster'), style: TextStyle(fontSize: 14)),
                  ),
                  if (seasonal) ...[
                    Text(tr('Winter'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                    SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        field('window-floor-winter', tr('Untergrenze'), floorWinter, 0, 50),
                        SizedBox(width: 12),
                        field('window-target-winter', tr('Ladelimit'), targetWinter, 50, 100),
                      ],
                    ),
                    SizedBox(height: 12),
                    Row(
                      children: [
                        month('window-from', tr('Winter von'), from, (picked) => from = picked),
                        SizedBox(width: 12),
                        month('window-to', tr('Winter bis'), to, (picked) => to = picked),
                      ],
                    ),
                  ],
                  if (carAvailable)
                    SwitchListTile(
                      key: ValueKey('window-to-car'),
                      contentPadding: EdgeInsets.zero,
                      value: toCar,
                      onChanged: (value) => setDialogState(() => toCar = value),
                      title: Text(tr('Ladelimit auch im Auto setzen'), style: TextStyle(fontSize: 14)),
                      subtitle: Text(
                        tr('Über die Tesla-Integration in Home Assistant: beim Speichern und beim Wechsel der Jahreszeit. Die Tesla-App zeigt dann dasselbe Limit. Ein zwischendurch von Hand gewähltes Limit bleibt. Steht das Auto ohne Empfang, holt Ladecockpit es nach, sobald es sich wieder meldet.'),
                        style: TextStyle(fontSize: 12, height: 1.35),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(tr('Abbrechen')),
              ),
              FilledButton(
                key: ValueKey('window-save'),
                onPressed: !valid ? null : () => Navigator.pop(dialogContext, <String, dynamic>{
                  'floor': percent(floor, 0, 50),
                  'target': percent(target, 50, 100),
                  'floor_winter': seasonal ? percent(floorWinter, 0, 50) : null,
                  'target_winter': seasonal ? percent(targetWinter, 50, 100) : null,
                  // Eine Liste wie "12,1,2" aus den Server-Einstellungen bleibt, solange die Monate nicht angefasst werden.
                  'winter_months': seasonal && (span != null || monthsTouched) ? '$from-$to' : savedMonths,
                  'to_car': toCar,
                }),
                child: Text(tr('Speichern')),
              ),
            ],
          );
        },
      ),
    );
    if (result == null || !mounted) return;
    try {
      final saved = await _client.saveChargeWindow(result);
      if (!mounted) return;
      final message = saved['car'] == 'set'
          ? trf('Gespeichert. Ladelimit im Auto auf {0} % gesetzt', [saved['car_target']])
          : saved['car'] == 'failed'
              ? tr('Gespeichert. Das Auto ist gerade nicht erreichbar; Ladecockpit setzt das Limit, sobald es sich wieder meldet.')
              : tr('Ladefenster gespeichert');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(error))));
    }
  }

  /// Reise-Knopf: ein Tipp stellt das Ladelimit im Auto auf 100 %, nach der Abfahrt stellt der Server es
  /// zurück (Ladelimit der Jahreszeit oder das von vorher). Läuft eine Reise, steht hier „Reise beenden“.
  Widget _tripRow(Map<String, dynamic>? trip) {
    final back = trip?['back'];
    final ending = trip?['phase'] == 'ending';
    final text = trip == null
        ? tr('Reise: auf 100 % laden')
        : ending
            ? trf('Reise vorbei: wieder {0} %, sobald das Auto erreichbar ist', [back])
            : trf('Reise: {0} %, nach der Abfahrt wieder {1} %', [trip['target'] ?? 100, back]);
    return Row(
      key: ValueKey('trip'),
      children: [
        Icon(Icons.luggage_outlined, size: 16,
          color: trip == null ? AppTheme.textSecondary : AppTheme.accentTeal),
        SizedBox(width: 8),
        Expanded(child: Text(text, style: TextStyle(fontSize: 13, height: 1.3))),
        if (!ending)
          TextButton(
            key: ValueKey(trip == null ? 'trip-start' : 'trip-stop'),
            onPressed: () => _toggleTrip(start: trip == null),
            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
            child: Text(trip == null ? tr('Starten') : tr('Reise beenden')),
          ),
      ],
    );
  }

  Future<void> _toggleTrip({required bool start}) async {
    try {
      final result = await _client.trip(start: start);
      if (!mounted) return;
      final failed = result['car'] == 'failed';
      final back = start ? (_map(result['trip']) ?? {})['back'] : result['back'];
      final message = start
          ? failed
              ? tr('Das Auto ist gerade nicht erreichbar; Ladecockpit setzt 100 %, sobald es sich wieder meldet.')
              : trf('Ladelimit im Auto auf 100 % gesetzt. Nach der Abfahrt wieder {0} %.', [back])
          : failed
              ? tr('Reise beendet. Das Auto ist gerade nicht erreichbar; Ladecockpit stellt das Limit zurück, sobald es sich wieder meldet.')
              : trf('Reise beendet, Ladelimit wieder {0} %', [back]);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(error))));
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
    // Auswertung bleibt wirtschaftlich: Fahrzeug- und Langzeitstatistiken
    // werden ausschließlich im Tab „Statistiken“ ausführlich dargestellt.
    const analysisKinds = {
      'slot', 'tariff', 'site', 'price', 'network', 'credit',
      'idle', 'reference', 'speed',
    };
    final tips = raw is List
        ? raw.whereType<Map<String, dynamic>>()
            .where((tip) => analysisKinds.contains(tip['kind']) &&
                (tip['text']?.toString() ?? '').isNotEmpty)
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
          'standby_alert' => Icons.battery_alert,
          'car_stale' => Icons.sync_problem,
          'tires' => Icons.tire_repair,
          'route' => Icons.navigation_outlined,
          'unplug' || 'unplug_live' => Icons.power_off_outlined,
          'preheat' => Icons.ac_unit_outlined,
          'drift' => Icons.trending_up_rounded,
          'tomorrow' => Icons.event_outlined,
          'calendar' => Icons.event_available_outlined,
          'year' => Icons.celebration_outlined,
          'budget' => Icons.savings_outlined,
          'nearby' => Icons.ev_station_outlined,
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
              _update(() => _radarSite = known.isNotEmpty ? site : null);
              _scrollToKey(buttonContext, _radarKey);
            },
            child: Text(label),
          ),
        );
      }
      if (go == 'sessions') {
        final query = action['query']?.toString() ?? '';
        return TextButton(
          onPressed: () => _update(() {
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
            onPressed: () async {
              _update(() => _selectedTab = 3);
              await WidgetsBinding.instance.endOfFrame;
              final target = _standbyKey.currentContext;
              if (target != null && target.mounted) {
                await Scrollable.ensureVisible(target,
                  duration: Duration(milliseconds: 350), curve: Curves.easeOutCubic);
              }
            },
            child: Text(tr('Zum Standverlust')),
          ),
        );
      }
      if (go == 'preheat' && _data?['preheat'] is Map) {
        return TextButton(
          onPressed: () => _update(() => _selectedTab = 3),
          child: Text(tr('Zum Vorheizen')),
        );
      }
      if (go == 'year' && _data?['year_review'] is Map) {
        return TextButton(
          onPressed: () => _update(() => _selectedTab = 3),
          child: Text(tr('Zu deinem Tesla-Jahr')),
        );
      }
      if (go == 'unplug' && _data?['unplug'] is Map) {
        return TextButton(
          onPressed: () => _update(() => _selectedTab = 3),
          child: Text(tr('Zu Wann abstecken')),
        );
      }
      if (go == 'month' && _areaOn('costs')) {
        return TextButton(
          onPressed: () => _update(() => _selectedTab = 0),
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
            margin: EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: EdgeInsets.fromLTRB(14, 14, 12, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MergeSemantics(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: EdgeInsets.only(top: 2),
                          child: Icon(iconOf(tip['kind']?.toString()),
                            color: tip['kind'] == 'idle' || tip['kind'] == 'speed'
                                ? AppTheme.warning : AppTheme.accentTeal,
                            size: 19),
                        ),
                        SizedBox(width: 12),
                        Expanded(child: Text(tip['text'].toString(),
                          softWrap: true,
                          style: TextStyle(height: 1.4))),
                      ],
                    ),
                  ),
                  if (actionOf(tip) case final action?)
                    Align(
                      alignment: Alignment.centerRight,
                      child: Padding(
                        padding: EdgeInsets.only(top: 4),
                        child: Theme(
                          data: Theme.of(context).copyWith(
                            visualDensity: VisualDensity.compact,
                          ),
                          child: action,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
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

  /// Beim Schnellladen: ab wann es langsam wird oder ab wann der Akku fürs Navigationsziel reicht.
  String? _unplugLine(Map<String, dynamic>? live) {
    if (live == null) return null;
    String hm(dynamic iso) {
      final t = DateTime.tryParse(iso?.toString() ?? '')?.toLocal();
      return t == null ? '–' : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    }
    final String? text;
    if (live['need'] is num) {
      text = live['enough'] == true
          ? trf('reicht schon für {0}', [live['destination']])
          : trf('für {0} reichen {1} %', [live['destination'], live['need']]) +
              (live['need_at'] != null ? ' · ${hm(live['need_at'])}' : '');
    } else if (live['knee'] is! num) {
      text = null;
    } else if (live['knee_at'] != null) {
      text = trf('ab {0} % langsam, gegen {1}', [live['knee'], hm(live['knee_at'])]);
    } else {
      text = trf('jetzt langsam: 10 % dauern etwa {0} min', [live['per_10_after'] ?? '?']);
    }
    return text == null ? null : '${tr('Abstecken')} · $text';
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
    final unplugLine = _unplugLine(_map(_map(_data?['unplug'])?['live']));
    final cond = _map(vehicle?['conditioning']);
    final condBattery = cond?['battery'] == true, condCabin = cond?['cabin'] == true;
    final inside = cond?['inside_temp'], goal = cond?['target_temp'];
    final condParts = <String>[
      if (condBattery && condCabin) tr('Akku und Innenraum werden vorkonditioniert')
      else if (condBattery) tr('Akku wird vorgeheizt')
      else if (condCabin) tr('Innenraum wird vorklimatisiert'),
      if (inside is num && goal is num)
        trf('innen {0} → {1} °C', [formatNumber(inside, 0), formatNumber(goal, 0)])
      else if (inside is num) trf('innen {0} °C', [formatNumber(inside, 0)]),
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
    final season = data['season']?.toString();
    // Ladefenster ändern gehört zum Bereich „Auto & Automatik“; ausgeblendet bleibt nur die Anzeige.
    final window = _areaOn('auto') ? _map(data['window']) : null;
    final trip = _map(data['trip']);
    final seasonTarget = data['season_target'] is num ? (data['season_target'] as num).round() : null;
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
            colors: AppTheme.heroGradient,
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
                        style: TextStyle(fontSize: 12, letterSpacing: 1.5,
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
                        Text(tr('LÄDT'), style: TextStyle(fontSize: 12,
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
                  color: AppTheme.textPrimary.withValues(alpha: 0.025),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppTheme.textPrimary.withValues(alpha: 0.045)),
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
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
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
                              backgroundColor: AppTheme.textPrimary.withValues(alpha: 0.07),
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
                                style: TextStyle(fontSize: 12, letterSpacing: 1.2,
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
                            style: TextStyle(fontSize: 12, letterSpacing: 1.3,
                              color: AppTheme.textSecondary, fontWeight: FontWeight.w700)),
                          SizedBox(height: 5),
                          Text(range == null ? '–' : trf('{0} km', [range]),
                            maxLines: 1, softWrap: false,
                            style: TextStyle(fontSize: compact ? 25 : 30,
                              fontWeight: FontWeight.w800, letterSpacing: -1.0)),
                          if (target != null) ...[
                            SizedBox(height: 4),
                            // Antippen stellt das Ladefenster ein (nur mit Server, der es speichern kann).
                            GestureDetector(
                              key: ValueKey('charge-window-edit'),
                              behavior: HitTestBehavior.opaque,
                              onTap: window == null ? null : () => _editChargeWindow(window),
                              child: Padding(
                                padding: EdgeInsets.symmetric(vertical: 4),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(data['target_source'] == 'car'
                                              ? trf('Ladelimit {0} % (Auto)', [target])
                                              : trf('Ladelimit {0} %', [target]),
                                            style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                                          if (season != null && data['floor'] is num && seasonTarget != null) ...[
                                            SizedBox(height: 3),
                                            // Ladefenster der Jahreszeit; gelb, wenn das Auto auf ein anderes Limit lädt.
                                            Text(trf(season == 'winter' ? 'Winter {0}–{1} %' : 'Sommer {0}–{1} %',
                                                  [(data['floor'] as num).round(), seasonTarget]),
                                              style: TextStyle(fontSize: 12,
                                                color: data['limit_hint'] != null
                                                    ? AppTheme.warning : AppTheme.textSecondary)),
                                          ],
                                        ],
                                      ),
                                    ),
                                    if (window != null) ...[
                                      SizedBox(width: 6),
                                      Icon(Icons.edit_outlined, size: 14, color: AppTheme.textSecondary,
                                        semanticLabel: tr('Ladefenster ändern')),
                                    ],
                                  ],
                                ),
                              ),
                            ),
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
                      color: AppTheme.textPrimary.withValues(alpha: 0.06),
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
                    style: TextStyle(fontSize: 12, letterSpacing: 0.8,
                      color: readingColor, fontWeight: FontWeight.w700))),
                  if (asOf != null)
                    Flexible(
                      child: Text(trf('Stand · {0}', [_dateTimeLabel(asOf)]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: TextStyle(fontSize: 12,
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
            if (condBattery || condCabin) ...[
              SizedBox(height: 11),
              Row(
                key: ValueKey('car-conditioning'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(condBattery ? Icons.battery_charging_full_rounded : Icons.thermostat_rounded,
                    size: 16, color: AppTheme.warning),
                  SizedBox(width: 8),
                  Expanded(child: Text(condParts.join(' · '),
                    style: TextStyle(fontSize: 13, height: 1.3))),
                ],
              ),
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
            if (data['charging'] == true && unplugLine != null) ...[
              SizedBox(height: 11),
              Row(
                key: ValueKey('car-unplug'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.power_off_outlined, size: 16, color: AppTheme.accentGreen),
                  SizedBox(width: 8),
                  Expanded(child: Text(unplugLine, style: TextStyle(fontSize: 13, height: 1.3))),
                ],
              ),
            ],
            if (_areaOn('auto') && (trip != null || data['trip_available'] == true)) ...[
              SizedBox(height: 11),
              _tripRow(trip),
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
                              style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
            _heroMonth(),
          ],
        ),
      ),
    );
  }

  /// Unten im Auto-Block: der Monat in einer Zeile, damit Akku, Ladeende und Kosten ohne Scrollen
  /// auf den ersten Bildschirm passen.
  Widget _heroMonth() {
    final month = _map(_data?['month']);
    final cost = month?['total_cost'] ?? month?['cost'];
    final sessions = month?['sessions'] ?? month?['count'];
    final price = month?['avg_price'];
    final stats = <(String, String)>[
      if (cost is num) (tr('Diesen Monat'), '${formatNumber(cost, 2)} €'),
      if (sessions is num) (tr('Ladungen'), formatNumber(sessions, 0)),
      if (price is num) (tr('Ø Preis'), trf('{0} €/kWh', [formatNumber(price, 2)])),
    ];
    if (stats.isEmpty) return SizedBox.shrink();
    final budget = _map(_data?['budget']);
    // Das Budget steht unter dem Monat, nicht in ihm: Der Monat selbst bleibt auf dem ersten Bildschirm.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          key: ValueKey('hero-month'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(height: 13),
            Container(height: 1, color: AppTheme.border),
            SizedBox(height: 11),
            Row(
              children: [
                for (final (label, value) in stats)
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                        SizedBox(height: 2),
                        Text(value, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
        if (_areaOn('costs') && _data?['month'] is Map) _budgetRow(budget),
      ],
    );
  }

  /// Monatsbudget (budget.py): Balken mit Stand, ein Tipp öffnet den Dialog zum Festlegen.
  Widget _budgetRow(Map<String, dynamic>? b) {
    if (b == null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: ValueKey('budget-set'),
          onPressed: _editBudget,
          icon: Icon(Icons.savings_outlined, size: 16),
          label: Text(tr('Monatsbudget festlegen')),
        ),
      );
    }
    final pct = b['pct'] is num ? (b['pct'] as num).toDouble() : 0.0;
    final state = b['state']?.toString();
    final color = state == 'over' ? AppTheme.error : state == 'warn' ? AppTheme.warning : AppTheme.accentGreen;
    final sub = state == 'over'
        ? trf('{0} € über dem Budget', [formatNumber((b['spent'] as num) - (b['amount'] as num), 2)])
        : trf('noch {0} € · hochgerechnet {1} €', [formatNumber(b['left'] ?? 0, 2), formatNumber(b['projected'] ?? 0, 2)]);
    return InkWell(
      key: ValueKey('budget'),
      onTap: _editBudget,
      child: Padding(
        padding: EdgeInsets.only(top: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(child: Text(trf('{0} € von {1} € Budget', [formatNumber(b['spent'] ?? 0, 2), formatNumber(b['amount'] ?? 0, 2)]),
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700))),
              Icon(Icons.edit_outlined, size: 15, color: AppTheme.textSecondary),
            ]),
            SizedBox(height: 5),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(value: (pct / 100).clamp(0.0, 1.0), minHeight: 6, color: color,
                backgroundColor: AppTheme.border),
            ),
            SizedBox(height: 4),
            Text(sub, style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
          ],
        ),
      ),
    );
  }

  Future<void> _editBudget() async {
    final current = _map(_data?['budget'])?['amount'];
    final controller = TextEditingController(text: current is num ? formatNumber(current, 0) : '');
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('Monatsbudget fürs Laden')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('Es zählen Rechnungen und Laden zu Hause. Ladecockpit warnt, wenn der Monat über das Budget zu laufen droht.'),
              style: TextStyle(fontSize: 13, color: AppTheme.textSecondary)),
            SizedBox(height: 12),
            TextField(
              key: ValueKey('budget-amount'),
              controller: controller,
              keyboardType: TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: tr('Budget pro Monat'), suffixText: '€'),
            ),
          ],
        ),
        actions: [
          if (current is num)
            TextButton(onPressed: () => Navigator.pop(dialogContext, 'off'), child: Text(tr('Abschalten'))),
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(tr('Abbrechen'))),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text), child: Text(tr('Speichern'))),
        ],
      ),
    );
    controller.dispose();
    if (result == null || !mounted) return;
    final value = result == 'off' ? null : double.tryParse(result.replaceAll(',', '.').trim());
    try {
      await _client.saveBudget(value != null && value > 0 ? value : null);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(value != null && value > 0 ? tr('Budget gespeichert') : tr('Budget abgeschaltet'))));
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(error))));
    }
  }

  /// Freie Plätze an den Superchargern rund ums Auto jetzt bei Tesla abfragen (nearby.py, weckt das Auto nicht).
  Future<void> _refreshNearby() async {
    try {
      final result = await _client.refreshNearby();
      if (!mounted) return;
      final message = switch (result) {
        'ok' => tr('Freie Plätze aktualisiert'),
        'asleep' => tr('Das Auto schläft. Ladecockpit weckt es nicht.'),
        'scope' => tr('Bitte neu bei Tesla anmelden und die Fahrzeugdaten erlauben.'),
        'wait' => tr('Gerade erst abgefragt – in einer Minute wieder.'),
        _ => tr('Tesla hat nicht geantwortet.'),
      };
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(error))));
    }
  }
}
