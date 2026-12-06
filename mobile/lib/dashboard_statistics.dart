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
    final available = [health, climate, seasons, standby, records, driving]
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
        if (health != null) _batteryHealthStats(health),
        if (climate != null) _temperatureStats(climate, data['insights']),
        if (seasons != null) _seasonStats(seasons, data['insights']),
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
                if (detail != null) Text(detail, style: TextStyle(color: AppTheme.textSecondary, fontSize: 11)),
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
                  style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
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
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700))),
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
        final points = filteredWeeks.map((week) =>
            (DateTime.parse(week['week'].toString()), (week['value'] as num).toDouble())).toList();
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
              color: AppTheme.textSecondary, fontSize: 11, fontWeight: FontWeight.w600)),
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
            if (points.length >= 2)
              SizedBox(
                key: ValueKey('battery-chart-${_statisticsRange}'),
                height: 150,
                width: double.infinity,
                child: CustomPaint(
                  painter: _BatteryRangeChartPainter(
                    points: points,
                    lineColor: AppTheme.accentGreen,
                    gridColor: AppTheme.textSecondary.withValues(alpha: 0.22),
                    labelColor: AppTheme.textSecondary,
                  ),
                ),
              )
            else
              Text(tr('Für diesen Zeitraum liegen noch nicht genügend Messpunkte vor.'),
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
            SizedBox(height: 6),
            Text(trf('{0} Messpunkte · geschätzte Reichweite im Wochenverlauf',
                [points.length]),
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 11)),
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
            band['kwh_per_100'] is num ? _statNumber(band['kwh_per_100']).toString() + ' kWh/100 ${_statisticsUnit()}' : '–',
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
                '_statNumber(band['kwh_per_100'])'),
          ], keyPrefix: 'temperature-consumption-chart'),
        ],
        if (tip != null) ...[
          SizedBox(height: 8),
          Text(tip['text']?.toString() ?? '', style: TextStyle(color: AppTheme.accentGreen, fontSize: 12)),
        ],
      ],
      subtitle: tr('Wie sich dein Energieverbrauch abhängig von der Außentemperatur verändert.'));
  }

  Widget _seasonStats(Map<String, dynamic> seasons, dynamic rawInsights) {
    final entries = seasons['seasons'] is List
        ? (seasons['seasons'] as List).whereType<Map>().toList()
        : <Map>[];
    final quarters = seasons['quarters'] is List
        ? (seasons['quarters'] as List).whereType<Map>().toList()
        : <Map>[];
    String seasonName(dynamic id) => id == 'winter' ? tr('Winterzeit') : tr('Sommerzeit');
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
            season['kwh_per_100'] is num ? _statNumber(season['kwh_per_100']).toString() + ' kWh/100 ${_statisticsUnit()}' : tr('Noch zu wenig Strecke'),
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
                '_statNumber(season['kwh_per_100'])'),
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
              tr(quarter['id']?.toString() ?? ''),
              quarter['kwh_per_100'] is num ? '${_statNumber(quarter['kwh_per_100'])} kWh/100 ${_statisticsUnit()}' : '–',
              detail: trf('{0} {1}', [_statNumber(quarter['distance'], 0), _statisticsUnit()]),
            ),
        ],
      ],
      subtitle: tr('Vergleich der letzten zwölf Monate nach Winter- und Sommerzeit sowie nach Jahreszeiten.'));
  }

  Widget _recordStats(Map<String, dynamic> records, dynamic rawInsights) {
    final definitions = <List<String>>[
      ['cheapest', 'Günstigster Ladepreis', '€/kWh'],
      ['fastest', 'Höchste Ladeleistung', 'kW'],
      ['biggest', 'Größte Lademenge', 'kWh'],
      ['priciest', 'Teuerster Ladepreis', '€/kWh'],
      ['longest_day', 'Längste Tagesstrecke', _statisticsUnit()],
      ['most_km_month', 'Meiste Kilometer im Monat', _statisticsUnit()],
      ['efficient_month', 'Effizientester Monat', 'kWh/100 ${_statisticsUnit()}'],
      ['cheapest_month', 'Günstigster Monat', '€/100 ${_statisticsUnit()}'],
    ];
    final rows = <Widget>[];
    for (final definition in definitions) {
      final record = _map(records[definition[0]]);
      if (record == null) continue;
      rows.add(_statisticsMetric(
        tr(definition[1]),
        '${_statNumber(record['value'])} ${definition[2]}',
        detail: record['month']?.toString() ?? _statDate(record['date']),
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


/// Zeichnet die wöchentlichen Reichweitenmessungen ohne zusätzliche Chart-Abhängigkeit.
class _BatteryRangeChartPainter extends CustomPainter {
  _BatteryRangeChartPainter({
    required this.points,
    required this.lineColor,
    required this.gridColor,
    required this.labelColor,
  });

  final List<(DateTime, double)> points;
  final Color lineColor;
  final Color gridColor;
  final Color labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2 || size.width <= 0 || size.height <= 0) return;
    const left = 8.0, right = 8.0, top = 12.0, bottom = 25.0;
    final plot = Rect.fromLTRB(left, top, size.width - right, size.height - bottom);
    final values = points.map((point) => point.$2);
    final minValue = values.reduce((a, b) => a < b ? a : b);
    final maxValue = values.reduce((a, b) => a > b ? a : b);
    final span = (maxValue - minValue).abs() < 0.1 ? 1.0 : maxValue - minValue;
    final gridPaint = Paint()..color = gridColor..strokeWidth = 1;
    for (var i = 0; i < 3; i++) {
      final y = plot.top + plot.height * i / 2;
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), gridPaint);
    }
    final path = Path();
    final positions = <Offset>[];
    for (var i = 0; i < points.length; i++) {
      final x = plot.left + plot.width * i / (points.length - 1);
      final y = plot.bottom - ((points[i].$2 - minValue) / span) * plot.height;
      final point = Offset(x, y);
      positions.add(point);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    final fillPath = Path.from(path)
      ..lineTo(positions.last.dx, plot.bottom)
      ..lineTo(positions.first.dx, plot.bottom)
      ..close();
    canvas.drawPath(fillPath, Paint()
      ..shader = LinearGradient(
        colors: [lineColor.withValues(alpha: 0.24), lineColor.withValues(alpha: 0.01)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      ).createShader(plot));
    canvas.drawPath(path, Paint()
      ..color = lineColor
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round);
    for (final point in positions) {
      canvas.drawCircle(point, 3.5, Paint()..color = lineColor);
      canvas.drawCircle(point, 1.5, Paint()..color = const Color(0xFF07110D));
    }
    final first = points.first.$1;
    final last = points.last.$1;
    final labels = [
      '${first.day.toString().padLeft(2, '0')}.${first.month.toString().padLeft(2, '0')}.',
      '${last.day.toString().padLeft(2, '0')}.${last.month.toString().padLeft(2, '0')}.',
    ];
    for (var i = 0; i < labels.length; i++) {
      final painter = TextPainter(
        text: TextSpan(text: labels[i], style: TextStyle(color: labelColor, fontSize: 10)),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(canvas, Offset(
        i == 0 ? plot.left : plot.right - painter.width,
        plot.bottom + 7,
      ));
    }
  }

  @override
  bool shouldRepaint(covariant _BatteryRangeChartPainter oldDelegate) =>
      oldDelegate.points != points || oldDelegate.lineColor != lineColor ||
      oldDelegate.gridColor != gridColor || oldDelegate.labelColor != labelColor;
}
