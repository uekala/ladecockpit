// Die Texte werden zur Laufzeit nachgeschlagen (tr), Widgets mit ihnen können also nicht const sein.
// ignore_for_file: prefer_const_constructors, prefer_const_literals_to_create_immutables, prefer_const_declarations, unnecessary_brace_in_string_interps
part of 'main.dart';

// Tab „Auswertung“: Verbrennervergleich, Kosten pro 100 km, Tarife, Preis-Radar und Kostenverlauf.

const _radarMinSlotSessions = 3;
const _radarMinSiteSessions = 2;

extension _DashboardAnalysis on _DashboardPageState {
  /// Was der Monat mit einem Verbrenner gekostet hätte, wie die Web-App es zeigt.
  Widget _fuelCompare(Map<String, dynamic>? compare, Map<String, dynamic>? month) {
    final fuel = compare?['fuel'];
    final equivalent = month?['fuel_equivalent'];
    final savings = month?['savings'];
    if (fuel is! Map) return SizedBox.shrink();
    final distance = month?['distance'];
    final minimum = month?['fuel_comparison_min_distance'] is num
        ? month!['fuel_comparison_min_distance'] as num : 100;
    if (distance is num && distance < minimum) {
      return Card(
        key: ValueKey('fuel-compare-min-distance'),
        margin: EdgeInsets.only(top: 10, bottom: 4),
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline, color: AppTheme.textSecondary, size: 19),
              SizedBox(width: 10),
              Expanded(child: Text(
                trf('Der Vergleich mit einem Verbrenner wird ab {0} km Fahrstrecke angezeigt. Aktuell erfasst: {1} km.',
                  [formatNumber(minimum, 0), formatNumber(distance, 0)]),
                style: TextStyle(color: AppTheme.textSecondary))),
            ],
          ),
        ),
      );
    }
    if (distance is! num || distance < minimum || equivalent is! num || savings is! num) return SizedBox.shrink();
    final consumption = fuel['consumption'];
    final dailyPrice = month?['fuel_price'];
    final price = dailyPrice is num ? dailyPrice : fuel['price'];
    final per100 = month?['per_100'];
    String euro(num value) => '${formatNumber(value, 2)} €';
    final priceText = price is num ? formatNumber(price, 3) : '–';
    final consumptionText = consumption is num ? formatNumber(consumption, 2) : '–';
    final carLine = dailyPrice is num
        ? trf('Verbrenner ({0} L/100 km · Ø {1} €/L je Tag)', [consumptionText, priceText])
        : fuel['source'] == 'paid'
            ? trf('Verbrenner ({0} L/100 km · {1} €/L bezahlt)', [consumptionText, priceText])
            : trf('Verbrenner ({0} L/100 km · {1} €/L)', [consumptionText, priceText]);
    final tesla = equivalent - savings;
    final good = savings >= 0;
    final comparisonLabel = good ? tr('Gespart') : tr('Mehrkosten');
    final comparisonAmount = euro(savings.abs());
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
      label: trf('Vergleich mit Verbrenner: {0} {1}, Tesla {2}, {3} {4}',
        [carLine, euro(equivalent), euro(tesla), comparisonLabel, comparisonAmount]),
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
                    trf('Vergleich mit Verbrenner · {0} km', [formatNumber(distance, 0)]),
                    style: TextStyle(fontWeight: FontWeight.w800))),
                ],
              ),
              SizedBox(height: 8),
              line(carLine, euro(equivalent)),
              line(per100 is num ? trf('Tesla ({0} € pro 100 km)', [formatNumber(per100, 2)]) : tr('Tesla'),
                euro(tesla)),
              Divider(height: 14),
              line(comparisonLabel, comparisonAmount,
                color: good ? AppTheme.accentGreen : AppTheme.warning, bold: true),
            ],
          ),
        ),
      ),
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
                if (_data?['sentry_auto'] is Map) _sentryRow(_data!['sentry_auto'] as Map),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Zeile „Wächter-Modus je Ort“ unter dem Standverlust; ein Tipp öffnet den Dialog.
  Widget _sentryRow(Map sentry) {
    final zones = sentry['zones'] is List ? (sentry['zones'] as List).map((z) => z.toString()).toList() : <String>[];
    final label = sentry['on'] == true
        ? trf('Wächter-Modus aus bei {0}, sonst an', [zones.join(', ')])
        : tr('Wächter-Modus je Ort: aus');
    return InkWell(
      key: ValueKey('sentry-edit'),
      onTap: _editSentry,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: EdgeInsets.only(top: 12, bottom: 4),
        child: Row(
          children: [
            Icon(Icons.shield_outlined, size: 18, color: AppTheme.textSecondary),
            SizedBox(width: 8),
            Expanded(child: Text(label, style: TextStyle(fontSize: 13))),
            Icon(Icons.edit_outlined, size: 16, color: AppTheme.textSecondary),
          ],
        ),
      ),
    );
  }

  /// Wächter-Modus je Ort einstellen: ein/aus und die Zonen, in denen er aus sein soll.
  Future<void> _editSentry() async {
    Map<String, dynamic> info;
    try {
      info = await _client.sentryAuto();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(error))));
      return;
    }
    if (!mounted) return;
    final names = <String>[
      for (final zone in (info['known_zones'] is List ? info['known_zones'] as List : const []))
        if (zone is Map && zone['name'] != null) zone['name'].toString(),
    ];
    final saved = info['zones'] is List ? (info['zones'] as List).map((z) => z.toString()).toList() : <String>[];
    for (final zone in saved) {
      if (!names.any((n) => n.toLowerCase() == zone.toLowerCase())) names.add(zone);
    }
    final chosen = <String>{
      for (final n in names)
        if (saved.any((z) => z.toLowerCase() == n.toLowerCase())) n,
    };
    var on = info['on'] == true;
    final place = info['place']?.toString();
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(tr('Wächter-Modus je Ort')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SwitchListTile(
                  key: ValueKey('sentry-on'),
                  contentPadding: EdgeInsets.zero,
                  value: on,
                  onChanged: (value) => setDialogState(() => on = value),
                  title: Text(tr('Wächter-Modus automatisch schalten'), style: TextStyle(fontSize: 14)),
                ),
                Text(tr('Aus in diesen Zonen'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                if (names.isEmpty)
                  Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(tr('Home Assistant hat noch keine Zonen. Orte wie Zuhause oder die Tiefgarage bei der Arbeit legst du unter Einstellungen → Bereiche & Zonen an.'),
                        style: TextStyle(fontSize: 12, height: 1.35, color: AppTheme.textSecondary)),
                  ),
                for (final name in names)
                  CheckboxListTile(
                    key: ValueKey('sentry-zone-$name'),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: chosen.contains(name),
                    onChanged: (value) => setDialogState(() => value == true ? chosen.add(name) : chosen.remove(name)),
                    title: Text(name, style: TextStyle(fontSize: 14)),
                  ),
                SizedBox(height: 8),
                Text(tr('Bei jedem Abstellen schaltet Ladecockpit den Wächter-Modus in diesen Zonen aus und überall sonst ein – über die Tesla-Integration in Home Assistant, meist innerhalb von 10 Minuten nach dem Parken. Schaltest du von Hand um, bleibt das bis zum nächsten Abstellen. Ohne Empfang (Tiefgarage) erreicht kein Befehl das Auto: Ladecockpit holt es nach, sobald das Auto sich wieder meldet und noch dort steht. Damit es dort auch ohne Empfang sicher aus ist, den Ort zusätzlich in der Tesla-App ausschließen (Wächter-Modus → Zuhause/Arbeit/Favoriten ausschließen).'),
                    style: TextStyle(fontSize: 12, height: 1.35, color: AppTheme.textSecondary)),
                if (place != null && place.isNotEmpty) ...[
                  SizedBox(height: 6),
                  Text(trf('Das Auto steht gerade: {0}.', [place == 'not_home' ? tr('außerhalb aller Zonen') : place]),
                      style: TextStyle(fontSize: 12, height: 1.35, color: AppTheme.textSecondary)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(tr('Abbrechen')),
            ),
            FilledButton(
              key: ValueKey('sentry-save'),
              onPressed: on && chosen.isEmpty ? null : () => Navigator.pop(dialogContext, true),
              child: Text(tr('Speichern')),
            ),
          ],
        ),
      ),
    );
    if (result != true || !mounted) return;
    try {
      final answer = await _client.saveSentryAuto(on, names.where(chosen.contains).toList());
      if (!mounted) return;
      final message = switch (answer['result']) {
        'on' => tr('Gespeichert. Wächter-Modus eingeschaltet'),
        'off' => tr('Gespeichert. Wächter-Modus ausgeschaltet'),
        'failed' => tr('Gespeichert. Das Auto ist gerade nicht erreichbar; Ladecockpit schaltet, sobald es sich wieder meldet.'),
        _ => tr('Wächter-Einstellung gespeichert'),
      };
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(error))));
    }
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
                          style: TextStyle(fontSize: 12, color: AppTheme.textSecondary))),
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
            Text(label, style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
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
            style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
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
                  onSelected: (_) => _update(() => _radarSite = null),
                ),
                for (final site in siteRadar)
                  ChoiceChip(
                    label: Text('${site['site'] ?? site['site_name']} · ${site['sessions'] ?? ''}'),
                    selected: identical(site, selectedSite),
                    onSelected: (_) => _update(() => _radarSite = site['site_name']?.toString()),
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
                final network = site['network'] == 'multipass' ? tr('MultiPass')
                    : site['network'] == 'direct' ? site['operator']?.toString() ?? tr('Andere Ladekarte')
                    : tr('Supercharger');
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

  Widget _costLegend(Color color, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(width: 9, height: 9, decoration: BoxDecoration(
        color: color, borderRadius: BorderRadius.circular(2))),
      SizedBox(width: 6),
      Text(label, style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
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
                              style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                            children: [
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  trf('Öffentlich: {0} € · Zuhause: {1}\nEnergie: öffentlich {2} kWh · zuhause {3}', [formatNumber(publicCost, 2), homeCostLabel, formatNumber(publicEnergy, 1), homeEnergyKnown ? trf('{0} kWh', [formatNumber(homeEnergy, 1)]) : tr('nicht erfasst')]),
                                  style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
                              ),
                              if (comparison != null)
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: Padding(
                                    padding: EdgeInsets.only(top: 6),
                                    child: Text(comparison,
                                      style: TextStyle(color: comparisonColor, fontSize: 12)),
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
                    style: TextStyle(color: AppTheme.textSecondary, fontSize: 12))),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
