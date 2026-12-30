// Statistiken aus demselben Dashboard-Payload wie die Weboberfläche.
// ignore_for_file: prefer_const_constructors, prefer_const_literals_to_create_immutables, prefer_const_declarations, unnecessary_brace_in_string_interps
part of 'main.dart';

extension _DashboardStatistics on _DashboardPageState {
  Widget _statisticsTab(Map<String, dynamic> data) {
    final health = _map(data['battery_health']);
    final climate = _map(data['climate']);
    final seasons = _map(data['seasons']);
    final standby = _map(data['standby']);
    final records = _map(data['records']);
    final driving = _map(data['driving']);
    final unplug = _map(_map(data['unplug'])?['profile']) == null ? null : _map(data['unplug']);
    final preheat = _map(data['preheat']);
    final year = _map(data['year_review']);
    final available = [health, climate, seasons, standby, records, driving, unplug, preheat, year]
        .where((value) => value != null).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _tabIntro(
          tr('Deine Fahrzeugstatistiken'),
          tr('Mehr über Akku und Fahrverhalten'),
          tr('Dieselben Langzeitdaten und Berechnungen wie in der Weboberfläche.'),
          Icons.insights_rounded,
        ),
        if (available == 0)
          _loadStatePanel(
            icon: Icons.insights_outlined,
            title: tr('Noch keine Statistiken verfügbar'),
            message: tr('Sobald genügend Fahrzeug-, Lade- und Fahrdaten vorliegen, erscheinen die Auswertungen hier.'),
            color: AppTheme.textSecondary,
          ),
        if (year != null) _yearStats(year),
        if (health != null) _batteryHealthStats(health),
        if (climate != null) _temperatureStats(climate, data['insights']),
        if (_map(data['drift']) != null) _driftStats(_map(data['drift'])!),
        if (seasons != null) _seasonStats(seasons, data['insights']),
        if (unplug != null) _unplugStats(unplug),
        if (preheat != null) _preheatStats(preheat),
        if (standby != null) _standby(standby),
        if (records != null) _recordStats(records, data['insights']),
        if (driving != null) _drivingStats(driving, data['slots']),
        SizedBox(height: 8),
        Text(
          tr('Die Statistiken werden vom Ladecockpit-Server geliefert. Fehlende Werte werden nicht geschätzt.'),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppTheme.textSecondary),
        ),
      ],
    );
  }

  Widget _statisticsCard(String title, IconData icon, List<Widget> children, {String? subtitle}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeading(title, icon: icon),
        Card(
          child: Padding(
            padding: EdgeInsets.fromLTRB(14, 14, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (subtitle != null) ...[
                  Text(subtitle, style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
                  SizedBox(height: 10),
                ],
                ...children,
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _statisticsMetric(String label, String value, {String? detail, bool highlight = false}) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
                if (detail != null) Text(detail, style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
              ],
            ),
          ),
          SizedBox(width: 10),
          Flexible(
            child: Text(value, textAlign: TextAlign.end,
              style: TextStyle(fontWeight: FontWeight.w800,
                color: highlight ? AppTheme.accentGreen : AppTheme.textPrimary)),
          ),
        ],
      ),
    );
  }

  String _statisticsUnit() => _data?['distance_unit']?.toString() ?? 'km';

  String _statNumber(dynamic value, [int digits = 1]) =>
      value is num ? formatNumber(value, digits) : '–';

  String _statDate(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    if (date == null) return '–';
    return '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}.${date.year}';
  }

  Widget _statisticsBars(List<(String, double, String)> items, {required String keyPrefix}) {
    final valid = items.where((item) => item.$2.isFinite && item.$2 >= 0).toList();
    if (valid.isEmpty) return SizedBox.shrink();
    final maxValue = valid.map((item) => item.$2).reduce((a, b) => a > b ? a : b);
    return Column(
      key: ValueKey(keyPrefix),
      children: [
        for (final item in valid)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                SizedBox(width: 76, child: Text(item.$1,
                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                  maxLines: 1, overflow: TextOverflow.ellipsis)),
                SizedBox(width: 8),
                Expanded(child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: maxValue <= 0 ? 0 : (item.$2 / maxValue).clamp(0.0, 1.0).toDouble(),
                    minHeight: 9,
                    backgroundColor: AppTheme.border,
                    color: AppTheme.accentGreen,
                  ),
                )),
                SizedBox(width: 8),
                SizedBox(width: 68, child: Text(item.$3, textAlign: TextAlign.end,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
              ],
            ),
          ),
      ],
    );
  }

  Widget _batteryHealthStats(Map<String, dynamic> health) {
    return StatefulBuilder(
      builder: (context, setLocalState) {
        final allWeeks = health['weeks'] is List
            ? (health['weeks'] as List).whereType<Map>().where((week) =>
                week['week'] is String && week['value'] is num).toList()
            : <Map>[];
        final sortedWeeks = [...allWeeks]..sort((a, b) =>
            DateTime.tryParse(a['week'].toString())?.compareTo(
              DateTime.tryParse(b['week'].toString()) ?? DateTime(1970)) ?? 0);
        final latest = sortedWeeks.isEmpty
            ? null
            : DateTime.tryParse(sortedWeeks.last['week'].toString());
        final filteredWeeks = sortedWeeks.where((week) {
          if (_statisticsRange == 'all' || latest == null) return true;
          final date = DateTime.tryParse(week['week'].toString());
          if (date == null) return false;
          final days = int.tryParse(_statisticsRange) ?? 365;
          return !date.isBefore(latest.subtract(Duration(days: days - 1)));
        }).toList();
        final rows = <Widget>[
          _statisticsMetric(tr('Reichweite bei 100 %'), '${_statNumber(health['range_at_100'], 0)} ${_statisticsUnit()}',
            highlight: true),
          _statisticsMetric(tr('Veränderung'), health['change_pct'] is num
              ? '${(health['change_pct'] as num) > 0 ? '+' : ''}${_statNumber(health['change_pct'])} %'
              : tr('Noch nicht genügend Messwerte'),
            detail: health['since'] == null ? null : trf('Seit {0}', [_statDate(health['since'])])),
          _statisticsMetric(tr('Messwerte'), _statNumber(health['samples'], 0)),
          if (health['dc_share'] is num)
            _statisticsMetric(tr('Supercharger-Anteil'), '${_statNumber(health['dc_share'], 0)} %'),
          if (allWeeks.isNotEmpty) ...[
            SizedBox(height: 12),
            Text(tr('Zeitraum der Messreihe'), style: TextStyle(
              color: AppTheme.textSecondary, fontSize: 12, fontWeight: FontWeight.w600)),
            SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final option in [
                  ['30', '30 Tage'], ['90', '90 Tage'], ['365', '12 Monate'], ['all', 'Gesamt']
                ])
                  ChoiceChip(
                    key: ValueKey('battery-range-${option[0]}'),
                    label: Text(tr(option[1])),
                    selected: _statisticsRange == option[0],
                    onSelected: (_) => setLocalState(() => _statisticsRange = option[0]),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
            SizedBox(height: 14),
            if (filteredWeeks.length >= 2)
              _BatteryHealthTrend(
                key: ValueKey('battery-health-trend-$_statisticsRange'),
                weeks: filteredWeeks,
                unit: _statisticsUnit(),
              )
            else
              Text(tr('Für diesen Zeitraum liegen noch nicht genügend Messpunkte vor.'),
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
            SizedBox(height: 6),
            Text(trf('{0} Messpunkte · geschätzte Reichweite im Wochenverlauf',
                [filteredWeeks.length]),
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
          ],
        ];
        return _statisticsCard(tr('Akku-Gesundheit'), Icons.battery_full_rounded, rows,
          subtitle: tr('Langfristige Entwicklung der vom Fahrzeug geschätzten Reichweite bei 100 % Ladung.'));
      },
    );
  }

  Widget _temperatureStats(Map<String, dynamic> climate, dynamic rawInsights) {
    final bands = climate['bands'] is List
        ? (climate['bands'] as List).whereType<Map>().toList()
        : <Map>[];
    String bandLabel(Map band) {
      final from = band['from'], to = band['to'];
      if (from == null) return trf('Unter {0} °C', [_statNumber(to, 0)]);
      if (to == null) return trf('Über {0} °C', [_statNumber(from, 0)]);
      return '${_statNumber(from, 0)} bis ${_statNumber(to, 0)} °C';
    }
    final insights = rawInsights is List ? rawInsights.whereType<Map>().toList() : <Map>[];
    final matchingTips = insights.where((item) => item['kind'] == 'climate').toList();
    final tip = matchingTips.isEmpty ? null : matchingTips.first;
    return _statisticsCard(
      tr('Verbrauch je Außentemperatur'),
      Icons.thermostat_rounded,
      [
        if (bands.isEmpty) Text(tr('Für den Temperaturvergleich liegen noch nicht genügend Daten vor.'),
          style: TextStyle(color: AppTheme.textSecondary)),
        for (final band in bands) ...[
          _statisticsMetric(
            bandLabel(band),
            band['kwh_per_100'] is num ? "${_statNumber(band['kwh_per_100'])} kWh/100 ${_statisticsUnit()}" : '–',
            detail: trf('{0} {1} · {2} Tage', [_statNumber(band['distance'], 0), _statisticsUnit(), _statNumber(band['days'], 0)]),
          ),
          if (band != bands.last) Divider(height: 1),
        ],
        if (bands.where((band) => band['kwh_per_100'] is num).length >= 2) ...[
          SizedBox(height: 10),
          Text(tr('Verbrauch im Temperaturvergleich'), style: TextStyle(fontWeight: FontWeight.w700)),
          SizedBox(height: 4),
          _statisticsBars([
            for (final band in bands.where((band) => band['kwh_per_100'] is num))
              (bandLabel(band), (band['kwh_per_100'] as num).toDouble(),
                _statNumber(band['kwh_per_100'])),
          ], keyPrefix: 'temperature-consumption-chart'),
        ],
        if (tip != null) ...[
          SizedBox(height: 8),
          Text(tip['text']?.toString() ?? '', style: TextStyle(color: AppTheme.accentGreen, fontSize: 12)),
        ],
      ],
      subtitle: tr('Wie sich dein Energieverbrauch abhängig von der Außentemperatur verändert.'));
  }

  /// Mehrverbrauch, den die Außentemperatur nicht erklärt (letzte Wochen gegen eigene Tage mit gleicher Temperatur).
  // Dein Tesla-Jahr: Rückblick auf das Kalenderjahr (yearreview.py).
  Widget _yearStats(Map<String, dynamic> y) {
    final unit = _statisticsUnit();
    String money(dynamic v, [int digits = 2]) => v is num ? '${_statNumber(v, digits)} €' : '–';
    String day(dynamic iso) {
      final d = DateTime.tryParse(iso?.toString() ?? '');
      return d == null ? '' : '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.';
    }
    final fav = _map(y['favorite']);
    final fastest = _map(y['fastest']);
    final cheapest = _map(y['cheapest']);
    final longest = _map(y['longest_day']);
    final change = y['per_100_change'];
    return _statisticsCard(trf('Dein Tesla-Jahr {0}', [y['year']]), Icons.celebration_outlined, [
      _statisticsMetric(tr('Gefahren'), y['distance'] is num ? '${_statNumber(y['distance'], 0)} $unit' : '–'),
      _statisticsMetric(tr('Ladungen'), _statNumber(y['sessions'], 0),
        detail: trf('{0} verschiedene Ladeorte', [y['sites']])),
      _statisticsMetric(tr('Ladekosten'), money(y['cost']),
        detail: y['per_100'] is num
            ? '${money(y['per_100'])} / 100 $unit${change is num ? ' · ${trf('{0} % zum Vorjahr', ['${change > 0 ? '+' : ''}$change'])}' : ''}'
            : null),
      if (y['saved'] is num && (y['saved'] as num) > 0)
        _statisticsMetric(tr('Günstiger als Verbrenner'), money(y['saved']), highlight: true,
          detail: y['litres'] is num ? trf('{0} l Sprit nicht verbrannt', [y['litres']]) : null),
      if (fav != null)
        _statisticsMetric(tr('Lieblings-Lader'), fav['site']?.toString() ?? '–',
          detail: trf('{0}-mal', [fav['sessions']])),
      if (longest != null)
        _statisticsMetric(tr('Längster Tag'), '${_statNumber(longest['km'], 0)} $unit', detail: day(longest['date'])),
      if (fastest != null)
        _statisticsMetric(tr('Schnellste Ladung'), '${_statNumber(fastest['kw'], 0)} kW',
          detail: '${fastest['site'] ?? ''} · ${day(fastest['date'])}'),
      if (cheapest != null)
        _statisticsMetric(tr('Günstigste Ladung'), '${money(cheapest['price'], 3)}/kWh',
          detail: '${cheapest['site'] ?? ''} · ${day(cheapest['date'])}'),
    ], subtitle: y['complete'] == true ? tr('Dein Jahresrückblick.') : tr('Das laufende Jahr bis heute.'));
  }

  // Ladeplan aus dem Kalender: Termine mit Strecke und Akku (calendarplan.py).
  Widget _calendarTrips(Map<String, dynamic> calendar) {
    final trips = calendar['trips'] is List ? (calendar['trips'] as List).whereType<Map>().take(3).toList() : <Map>[];
    final unit = calendar['unit']?.toString() ?? 'km';
    return _statisticsCard(tr('Termine mit Fahrt'), Icons.event_available_outlined, [
      for (final t in trips)
        _statisticsMetric(
          '${_shortDateLabel(t['start'])}${t['all_day'] == true ? '' : ' ${t['time']}'} · ${t['place'] ?? t['title'] ?? ''}',
          '−${_statNumber(t['pct'], 0)} %',
          detail: trf('{0} {1} hin und zurück · {2} % → {3} %', [
            _statNumber(t['km'] is num ? (t['km'] as num) * 2 : null, 0), unit, t['soc_before'],
            t['end_soc'] is num ? ((t['end_soc'] as num) < 0 ? 0 : t['end_soc']) : '–',
          ]) + (t['stop'] == true ? ' · ${tr('Ladestopp')}'
              : t['low'] == true ? ' · ${trf('auf {0} % laden', [t['need']])}' : ''),
          highlight: t['low'] == true,
        ),
    ], subtitle: tr('Aus deinem Kalender in Home Assistant, ohne Laden zwischendurch.'));
  }

  Widget _driftStats(Map<String, dynamic> drift) {
    final kwh = drift['kwh_actual'] is num;
    String val(String k) => kwh ? '${_statNumber(drift['kwh_$k'])} kWh' : '${_statNumber(drift[k])} %';
    final more = drift['more_pct'] is num ? drift['more_pct'] as num : 0;
    final insights = _data?['insights'] is List ? (_data!['insights'] as List).whereType<Map>().toList() : <Map>[];
    final tips = insights.where((i) => i['kind'] == 'drift').toList();
    final tip = drift['flag'] == true && tips.isNotEmpty ? tips.first : null;
    return _statisticsCard(tr('Mehr, als die Kälte erklärt?'), Icons.trending_up_rounded, [
      _statisticsMetric(trf('Letzte {0} Tage', [drift['days']]), '${val('actual')} / 100 ${_statisticsUnit()}',
        detail: trf('erwartet {0} · {1} % · im Schnitt {2} °C',
          [val('expected'), '${more > 0 ? '+' : ''}${_statNumber(more, 0)}', _statNumber(drift['temp'], 0)]),
        highlight: drift['flag'] == true),
      if (tip != null) ...[
        SizedBox(height: 8),
        Text(tip['text']?.toString() ?? '', style: TextStyle(color: AppTheme.warning, fontSize: 12)),
      ],
    ], subtitle: trf('Erwartet aus deinen eigenen Tagen mit derselben Außentemperatur ({0} Tage davor).', [drift['base_days']]));
  }

  Widget _seasonStats(Map<String, dynamic> seasons, dynamic rawInsights) {
    final entries = seasons['seasons'] is List
        ? (seasons['seasons'] as List).whereType<Map>().toList()
        : <Map>[];
    final quarters = seasons['quarters'] is List
        ? (seasons['quarters'] as List).whereType<Map>().toList()
        : <Map>[];
    String seasonName(dynamic id) => id == 'winter' ? tr('Winterzeit') : tr('Sommerzeit');
    String quarterName(dynamic id) => switch (id) {
          'winter' => tr('Winter'),
          'spring' => tr('Frühling'),
          'summer' => tr('Sommer'),
          'autumn' => tr('Herbst'),
          _ => '$id',
        };
    final insights = rawInsights is List ? rawInsights.whereType<Map>().toList() : <Map>[];
    final matchingTips = insights.where((item) => item['kind'] == 'season').toList();
    final tip = matchingTips.isEmpty ? null : matchingTips.first;
    return _statisticsCard(
      tr('Winter gegen Sommer'),
      Icons.wb_sunny_outlined,
      [
        for (final season in entries) ...[
          _statisticsMetric(
            seasonName(season['id']) + (season['id'] == seasons['current'] ? ' · ${tr('Aktuell')}' : ''),
            season['kwh_per_100'] is num ? "${_statNumber(season['kwh_per_100'])} kWh/100 ${_statisticsUnit()}" : tr('Noch zu wenig Strecke'),
            detail: trf('{0} {1} · {2}', [_statNumber(season['distance'], 0), _statisticsUnit(),
              season['per_100'] is num ? '${_statNumber(season['per_100'], 2)} €/100 ${_statisticsUnit()}' : '–']),
          ),
          if (season != entries.last) Divider(height: 1),
        ],
        if (entries.where((season) => season['kwh_per_100'] is num).length >= 2) ...[
          SizedBox(height: 10),
          Text(tr('Verbrauch Winter und Sommer'), style: TextStyle(fontWeight: FontWeight.w700)),
          SizedBox(height: 4),
          _statisticsBars([
            for (final season in entries.where((season) => season['kwh_per_100'] is num))
              (seasonName(season['id']), (season['kwh_per_100'] as num).toDouble(),
                _statNumber(season['kwh_per_100'])),
          ], keyPrefix: 'season-consumption-chart'),
        ],
        if (tip != null) ...[
          SizedBox(height: 8),
          Text(tip['text']?.toString() ?? '', style: TextStyle(color: AppTheme.accentGreen, fontSize: 12)),
        ],
        if (quarters.isNotEmpty) ...[
          SizedBox(height: 12),
          Text(tr('Jahreszeiten im Detail'), style: TextStyle(fontWeight: FontWeight.w700)),
          for (final quarter in quarters)
            _statisticsMetric(
              quarterName(quarter['id']),
              quarter['kwh_per_100'] is num ? '${_statNumber(quarter['kwh_per_100'])} kWh/100 ${_statisticsUnit()}' : '–',
              detail: trf('{0} {1}', [_statNumber(quarter['distance'], 0), _statisticsUnit()]),
            ),
        ],
      ],
      subtitle: tr('Vergleich der letzten zwölf Monate nach Winter- und Sommerzeit sowie nach Jahreszeiten.'));
  }

  /// Wann abstecken: Minuten für 10 % je Bereich des Akkus, der Knick und der Rückblick (wie in der Web-App).
  Widget _unplugStats(Map<String, dynamic> unplug) {
    final profile = _map(unplug['profile'])!;
    final review = _map(unplug['review']);
    final bins = profile['bins'] is List ? (profile['bins'] as List).whereType<Map>().toList() : <Map>[];
    final knee = profile['knee'];
    final fast = profile['fast'] is num ? (profile['fast'] as num) * 10 : null;
    final rows = <Widget>[
      Text(
        knee is num
            ? trf('Am schnellsten lädt dein Tesla mit etwa {0} min pro 10 %. Ab {1} % dauert jedes Prozent mindestens doppelt so lange – darüber lohnt sich Abstecken meist.',
                [_statNumber(fast), knee])
            : trf('Bis {0} % lädt dein Tesla gleichmäßig schnell; einen klaren Punkt, ab dem es langsam wird, gibt es noch nicht.',
                [bins.isEmpty ? '–' : bins.last['to']]),
        style: TextStyle(fontSize: 13, height: 1.35),
      ),
      SizedBox(height: 10),
      Text(tr('Minuten pro 10 %'), style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
      _statisticsBars([
        for (final b in bins)
          if (b['min_per_pct'] is num)
            ('${b['from']}–${b['to']} %', (b['min_per_pct'] as num) * 10.0, '${_statNumber((b['min_per_pct'] as num) * 10)} min'),
      ], keyPrefix: 'unplug-bars'),
    ];
    if (review != null) {
      rows.add(SizedBox(height: 8));
      rows.add(Text(
        (review['over'] is num && (review['over'] as num) > 0)
            ? trf('Letzte 90 Tage: Bei {0} von {1} Schnellladungen hast du über {2} % hinaus geladen, im Schnitt {3} min für {4} %. Im schnellen Bereich wären es {5} min gewesen.',
                [review['over'], review['sessions'], review['knee'], review['over_min'], review['over_pct'], review['fast_min']])
            : trf('Letzte 90 Tage: Bei keiner von {0} Schnellladungen hast du weit über {1} % hinaus geladen.',
                [review['sessions'], review['knee']]),
        style: TextStyle(color: AppTheme.accentGreen, fontSize: 12),
      ));
    }
    return _statisticsCard(tr('Wann abstecken'), Icons.power_off_outlined, rows,
      subtitle: trf('Aus dem Akkustand während {0} deiner Schnellladungen (Ø ab 25 kW). Ladecockpit rechnet nur, es beendet kein Laden.',
        [profile['sessions']]));
  }

  /// Hat sich das Vorheizen gelohnt? Schnellladungen bei Kälte mit und ohne vorgeheizten Akku.
  Widget _preheatStats(Map<String, dynamic> preheat) {
    String group(Map<String, dynamic>? g) => g == null
        ? tr('noch keine')
        : trf('{0} Ladungen · {1} min pro 10 % · Ø {2} kW', [
            g['sessions'], _statNumber(g['min_per_10']), _statNumber(g['avg_kw'], 0)]);
    final saved = preheat['saved_min'];
    final verdict = saved is! num
        ? tr('Noch zu wenige Schnellladungen mit und ohne Vorheizen für einen Vergleich.')
        : saved >= 2
            ? trf('Mit vorgeheiztem Akku ist eine Ladung von 20 auf 70 % etwa {0} min schneller.', [saved])
            : tr('Bisher hat das Vorheizen das Laden kaum schneller gemacht.');
    final kwh = preheat['heat_kwh'];
    final cost = preheat['heat_cost'];
    return _statisticsCard(tr('Hat sich das Vorheizen gelohnt?'), Icons.ac_unit_outlined, [
      _statisticsMetric(tr('Vorgeheizt'), '', detail: group(_map(preheat['with']))),
      _statisticsMetric(tr('Nicht vorgeheizt'), '', detail: group(_map(preheat['without']))),
      SizedBox(height: 8),
      Text(
        kwh is num
            ? '$verdict ${trf('Das Heizen kostete im Schnitt {0} kWh ({1}).', [_statNumber(kwh), cost is num ? '${_statNumber(cost, 2)} €' : '–'])}'
            : verdict,
        style: TextStyle(color: AppTheme.accentGreen, fontSize: 12),
      ),
    ], subtitle: preheat['cold'] == true
        ? trf('Schnellladungen (Ø ab 25 kW) unter {0} °C außen; vorgeheizt heißt: Die Akkuheizung lief in der Stunde vor dem Laden.',
            [_statNumber(preheat['cold_c'], 0)])
        : tr('Schnellladungen (Ø ab 25 kW); vorgeheizt heißt: Die Akkuheizung lief in der Stunde vor dem Laden.'));
  }

  Widget _recordStats(Map<String, dynamic> records, dynamic rawInsights) {
    // Schlüssel, Titel, Einheit, Nachkommastellen
    final definitions = <(String, String, String, int)>[
      ('cheapest', 'Günstigster Ladepreis', '€/kWh', 3),
      ('fastest', 'Höchste Ladeleistung', 'kW', 1),
      ('biggest', 'Größte Lademenge', 'kWh', 1),
      ('priciest', 'Teuerster Ladepreis', '€/kWh', 3),
      ('longest_day', 'Längste Tagesstrecke', _statisticsUnit(), 0),
      ('most_km_month', 'Meiste Kilometer im Monat', _statisticsUnit(), 0),
      ('efficient_month', 'Effizientester Monat', 'kWh/100 ${_statisticsUnit()}', 1),
      ('cheapest_month', 'Günstigster Monat', '€/100 ${_statisticsUnit()}', 2),
    ];
    final rows = <Widget>[];
    for (final (key, title, unit, digits) in definitions) {
      final record = _map(records[key]);
      if (record == null) continue;
      rows.add(_statisticsMetric(
        tr(title),
        '${_statNumber(record['value'], digits)} $unit',
        detail: record['month'] is String ? monthLabel(appLanguage, record['month'] as String) : _statDate(record['date']),
        highlight: true,
      ));
    }
    final insights = rawInsights is List ? rawInsights.whereType<Map>().toList() : <Map>[];
    final matchingTips = insights.where((item) => item['kind'] == 'record').toList();
    final tip = matchingTips.isEmpty ? null : matchingTips.first;
    if (tip != null) {
      rows.add(SizedBox(height: 8));
      rows.add(Text(tip['text']?.toString() ?? '', style: TextStyle(color: AppTheme.accentGreen, fontSize: 12)));
    }
    if (rows.isEmpty) rows.add(Text(tr('Noch keine Rekorde erfasst.'), style: TextStyle(color: AppTheme.textSecondary)));
    return _statisticsCard(tr('Bestwerte & Rekorde'), Icons.emoji_events_outlined, rows);
  }

  Widget _drivingStats(Map<String, dynamic> driving, dynamic rawSlots) {
    final weekdays = driving['by_weekday'] is List
        ? (driving['by_weekday'] as List).whereType<Map>().toList()
        : <Map>[];
    final slots = driving['by_slot'] is List
        ? (driving['by_slot'] as List).whereType<Map>().toList()
        : <Map>[];
    final buckets = driving['buckets'] is List
        ? (driving['buckets'] as List).whereType<Map>().toList()
        : <Map>[];
    final slotLabels = <String, String>{};
    if (rawSlots is List) {
      for (final slot in rawSlots.whereType<Map>()) {
        slotLabels[slot['id']?.toString() ?? ''] = '${slot['label'] ?? slot['id']} (${slot['range'] ?? ''})';
      }
    }
    final weekdayNames = appLanguage == 'en'
        ? ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']
        : ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
    final rows = <Widget>[
      _statisticsMetric(tr('Gesamtstrecke'), '${_statNumber(driving['distance'], 0)} ${_statisticsUnit()}'),
      _statisticsMetric(tr('Strecke pro Tag'), '${_statNumber(driving['per_day'], 0)} ${_statisticsUnit()}',
        detail: tr('Durchschnitt über alle Kalendertage')),
      if (driving['per_driving_day'] is num)
        _statisticsMetric(tr('Strecke pro Fahrtag'), '${_statNumber(driving['per_driving_day'], 0)} ${_statisticsUnit()}'),
      _statisticsMetric(tr('Anteil der Fahrtage'), '${_statNumber((driving['driving_days_share'] as num? ?? 0) * 100, 0)} %'),
      _statisticsMetric(tr('Fahrten insgesamt'), _statNumber(driving['trips'], 0)),
      _statisticsMetric(tr('Fahrten pro Woche'), _statNumber(driving['trips_per_week'])),
      if (driving['trip_avg'] is num)
        _statisticsMetric(tr('Durchschnittliche Fahrt'), '${_statNumber(driving['trip_avg'], 0)} ${_statisticsUnit()}'),
      if (driving['trip_median'] is num)
        _statisticsMetric(tr('Typische Fahrt'), '${_statNumber(driving['trip_median'], 0)} ${_statisticsUnit()}'),
      if (_map(driving['longest_trip']) != null)
        _statisticsMetric(tr('Längste Fahrt'),
          '${_statNumber(_map(driving['longest_trip'])!['km'], 0)} ${_statisticsUnit()}',
          detail: _statDate(_map(driving['longest_trip'])!['date'])),
      if (weekdays.isNotEmpty) ...[
        SizedBox(height: 10),
        Text(tr('Fahrleistung nach Wochentag'), style: TextStyle(fontWeight: FontWeight.w700)),
        for (final day in weekdays)
          _statisticsMetric(
            weekdayNames[(day['day'] as num? ?? 0).toInt().clamp(0, 6).toInt()],
            day['km'] is num ? '${_statNumber(day['km'], 0)} ${_statisticsUnit()}' : '–',
            detail: trf('Anteil {0} %', [_statNumber((day['share'] as num? ?? 0) * 100, 0)]),
          ),
        if (weekdays.any((day) => day['km'] is num)) ...[
          SizedBox(height: 6),
          _statisticsBars([
            for (final day in weekdays.where((day) => day['km'] is num))
              (weekdayNames[(day['day'] as num? ?? 0).toInt().clamp(0, 6).toInt()],
                (day['km'] as num).toDouble(), _statNumber(day['km'], 0)),
          ], keyPrefix: 'driving-weekday-chart'),
        ],
      ],
      if (slots.isNotEmpty) ...[
        SizedBox(height: 10),
        Text(tr('Fahrten nach Tageszeit'), style: TextStyle(fontWeight: FontWeight.w700)),
        for (final slot in slots)
          _statisticsMetric(slotLabels[slot['id']?.toString()] ?? slot['id']?.toString() ?? '–',
            '${_statNumber((slot['share'] as num? ?? 0) * 100, 0)} %',
            detail: slot['km'] is num ? '${_statNumber(slot['km'], 0)} ${_statisticsUnit()}' : null),
      ],
      if (buckets.isNotEmpty) ...[
        SizedBox(height: 10),
        Text(tr('Fahrten nach Länge'), style: TextStyle(fontWeight: FontWeight.w700)),
        for (final bucket in buckets)
          _statisticsMetric(
            tr(switch (bucket['id']) {
              'short' => 'Kurzstrecke',
              'city' => 'Stadt',
              'regional' => 'Regional',
              'long' => 'Langstrecke',
              _ => bucket['id']?.toString() ?? '–',
            }),
            trf('{0} Fahrten', [_statNumber(bucket['trips'], 0)]),
            detail: trf('{0} {1} · {2} % der Strecke', [
              _statNumber(bucket['km'], 0), _statisticsUnit(),
              _statNumber((bucket['share_km'] as num? ?? 0) * 100, 0),
            ]),
          ),
        if (buckets.any((bucket) => bucket['trips'] is num)) ...[
          SizedBox(height: 6),
          _statisticsBars([
            for (final bucket in buckets.where((bucket) => bucket['trips'] is num))
              (tr(switch (bucket['id']) {
                'short' => 'Kurzstrecke',
                'city' => 'Stadt',
                'regional' => 'Regional',
                'long' => 'Langstrecke',
                _ => bucket['id']?.toString() ?? '–',
              }), (bucket['trips'] as num).toDouble(), _statNumber(bucket['trips'], 0)),
          ], keyPrefix: 'driving-trip-length-chart'),
        ],
      ],
    ];
    return _statisticsCard(tr('So fährst du'), Icons.route_rounded, rows,
      subtitle: trf('Ausgewertet über {0} Tage Fahrdaten.', [_statNumber(driving['days'], 0)]));
  }
}


/// Interaktiver Verlauf der vom Fahrzeug geschätzten 100-%-Reichweite.
/// Die Rohwerte und Datumsangaben kommen unverändert aus dem Dashboard-Payload.
class _BatteryHealthTrend extends StatefulWidget {
  const _BatteryHealthTrend({super.key, required this.weeks, required this.unit});

  final List<Map> weeks;
  final String unit;

  @override
  State<_BatteryHealthTrend> createState() => _BatteryHealthTrendState();
}

class _BatteryHealthTrendState extends State<_BatteryHealthTrend> {
  int? _selectedIndex;

  @override
  Widget build(BuildContext context) {
    final points = widget.weeks
        .where((week) => week['value'] is num)
        .toList(growable: false);
    if (points.length < 2) return SizedBox.shrink();

    final selected = (_selectedIndex ?? points.length - 1)
        .clamp(0, points.length - 1);
    final selectedPoint = points[selected];
    final selectedDate = DateTime.tryParse(
      selectedPoint['week']?.toString() ?? selectedPoint['date']?.toString() ?? '',
    )?.toLocal();
    final dateLabel = selectedDate == null
        ? '–'
        : '${selectedDate.day.toString().padLeft(2, '0')}.${selectedDate.month.toString().padLeft(2, '0')}.${selectedDate.year}';
    final value = selectedPoint['value'] as num;
    // Für die Sprachausgabe: der Wert eines Punkts samt Datum.
    String spoken(int index) {
      final point = points[index];
      final date = DateTime.tryParse(
        point['week']?.toString() ?? point['date']?.toString() ?? '',
      )?.toLocal();
      final day = date == null
          ? '–'
          : '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}.${date.year}';
      return '${formatNumber(point['value'] as num, 0)} ${widget.unit} · $day';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(height: 8),
        Text(
          '${formatNumber(value, 0)} ${widget.unit} · $dateLabel',
          key: ValueKey('battery-health-selected-value'),
          style: TextStyle(
            color: AppTheme.accentGreen,
            fontWeight: FontWeight.w800,
            fontSize: 13,
          ),
        ),
        SizedBox(height: 8),
        SizedBox(
          height: 112,
          width: double.infinity,
          child: LayoutBuilder(
            builder: (context, constraints) => Semantics(
              // Ohne Sehen bedienbar: Wert vorlesen, mit Wischen zum Nachbarpunkt.
              label: tr('Verlauf der geschätzten Reichweite'),
              value: spoken(selected),
              // Wer „erhöhen“ oder „verringern“ anbietet, muss auch sagen, wohin es führt.
              increasedValue: selected < points.length - 1 ? spoken(selected + 1) : null,
              decreasedValue: selected > 0 ? spoken(selected - 1) : null,
              onIncrease: selected < points.length - 1
                  ? () => setState(() => _selectedIndex = selected + 1)
                  : null,
              onDecrease: selected > 0
                  ? () => setState(() => _selectedIndex = selected - 1)
                  : null,
              child: GestureDetector(
              key: ValueKey('battery-health-trend'),
              behavior: HitTestBehavior.opaque,
              onTapDown: (details) {
                final width = constraints.maxWidth;
                if (width <= 0) return;
                final index = ((details.localPosition.dx / width) *
                        points.length)
                    .floor()
                    .clamp(0, points.length - 1);
                setState(() => _selectedIndex = index);
              },
              child: CustomPaint(
                painter: _BatteryHealthTrendPainter(
                  values: points.map((point) => (point['value'] as num).toDouble()).toList(),
                  selectedIndex: selected,
                  lineColor: AppTheme.accentGreen,
                  gridColor: AppTheme.textSecondary.withValues(alpha: 0.2),
                ),
                child: SizedBox.expand(),
              ),
              ),
            ),
          ),
        ),
        Text(
          tr('Geschätzte Reichweite im Wochenverlauf · Tippe auf den Verlauf'),
          style: TextStyle(color: AppTheme.textSecondary, fontSize: 12),
        ),
      ],
    );
  }
}

class _BatteryHealthTrendPainter extends CustomPainter {
  const _BatteryHealthTrendPainter({
    required this.values,
    required this.selectedIndex,
    required this.lineColor,
    required this.gridColor,
  });

  final List<double> values;
  final int selectedIndex;
  final Color lineColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2 || size.isEmpty) return;
    const inset = 8.0;
    final chart = Rect.fromLTWH(
      inset,
      inset,
      size.width - inset * 2,
      size.height - inset * 2,
    );
    final minValue = values.reduce((a, b) => a < b ? a : b);
    final maxValue = values.reduce((a, b) => a > b ? a : b);
    final span = maxValue - minValue;
    double yFor(double value) => chart.bottom -
        (span == 0 ? 0.5 : (value - minValue) / span) * chart.height;
    final points = List<Offset>.generate(values.length, (index) {
      final x = chart.left + chart.width * index / (values.length - 1);
      return Offset(x, yFor(values[index]));
    });

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var i = 0; i < 3; i++) {
      final y = chart.top + chart.height * i / 2;
      canvas.drawLine(Offset(chart.left, y), Offset(chart.right, y), gridPaint);
    }

    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      path.lineTo(points[i].dx, points[i].dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = lineColor
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    final area = Path.from(path)
      ..lineTo(points.last.dx, chart.bottom)
      ..lineTo(points.first.dx, chart.bottom)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          colors: [
            lineColor.withValues(alpha: 0.24),
            lineColor.withValues(alpha: 0.01),
          ],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(chart),
    );

    final selected = points[selectedIndex.clamp(0, points.length - 1)];
    canvas.drawLine(
      Offset(selected.dx, chart.top),
      Offset(selected.dx, chart.bottom),
      Paint()
        ..color = lineColor.withValues(alpha: 0.55)
        ..strokeWidth = 1,
    );
    canvas.drawCircle(
      selected,
      5,
      Paint()..color = lineColor,
    );
    canvas.drawCircle(
      selected,
      2,
      Paint()..color = AppTheme.background,
    );
  }

  @override
  bool shouldRepaint(covariant _BatteryHealthTrendPainter oldDelegate) =>
      oldDelegate.values != values ||
      oldDelegate.selectedIndex != selectedIndex ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.gridColor != gridColor;
}
