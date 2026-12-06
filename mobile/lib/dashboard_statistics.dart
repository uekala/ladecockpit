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

  Widget _batteryHealthStats(Map<String, dynamic> health) {
    final weeks = health['weeks'] is List
        ? (health['weeks'] as List).whereType<Map>().toList()
        : <Map>[];
    final values = weeks.map((week) => week['value'])
        .whereType<num>().toList();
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
    ];
    if (values.length >= 2) {
      final minValue = values.reduce((a, b) => a < b ? a : b).toDouble();
      final maxValue = values.reduce((a, b) => a > b ? a : b).toDouble();
      final span = maxValue - minValue;
      rows.add(_BatteryHealthTrend(weeks: weeks, unit: _statisticsUnit()));
    }
    return _statisticsCard(tr('Akku-Gesundheit'), Icons.battery_full_rounded, rows,
      subtitle: tr('Langfristige Entwicklung der vom Fahrzeug geschätzten Reichweite bei 100 % Ladung.'));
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
            band['kwh_per_100'] is num ? '${_statNumber(band['kwh_per_100'])} kWh/100 ${_statisticsUnit()}' : '–',
            detail: trf('{0} {1} · {2} Tage', [_statNumber(band['distance'], 0), _statisticsUnit(), _statNumber(band['days'], 0)]),
          ),
          if (band != bands.last) Divider(height: 1),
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
            season['kwh_per_100'] is num ? '${_statNumber(season['kwh_per_100'])} kWh/100 ${_statisticsUnit()}' : tr('Noch zu wenig Strecke'),
            detail: trf('{0} {1} · {2}', [_statNumber(season['distance'], 0), _statisticsUnit(),
              season['per_100'] is num ? '${_statNumber(season['per_100'], 2)} €/100 ${_statisticsUnit()}' : '–']),
          ),
          if (season != entries.last) Divider(height: 1),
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
      ],
    ];
    return _statisticsCard(tr('So fährst du'), Icons.route_rounded, rows,
      subtitle: trf('Ausgewertet über {0} Tage Fahrdaten.', [_statNumber(driving['days'], 0)]));
  }
}


/// Interaktiver Verlauf der vom Fahrzeug geschätzten 100-%-Reichweite.
/// Die Rohwerte und Datumsangaben kommen unverändert aus dem Dashboard-Payload.
class _BatteryHealthTrend extends StatefulWidget {
  const _BatteryHealthTrend({required this.weeks, required this.unit});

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
      selectedPoint['date']?.toString() ?? '',
    )?.toLocal();
    final dateLabel = selectedDate == null
        ? '–'
        : '${selectedDate.day.toString().padLeft(2, '0')}.${selectedDate.month.toString().padLeft(2, '0')}.${selectedDate.year}';
    final value = selectedPoint['value'] as num;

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
            builder: (context, constraints) => GestureDetector(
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
        Text(
          tr('Geschätzte Reichweite im Wochenverlauf · Tippe auf den Verlauf'),
          style: TextStyle(color: AppTheme.textSecondary, fontSize: 11),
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
    final yFor = (double value) => chart.bottom -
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
      Paint()..color = Colors.black,
    );
  }

  @override
  bool shouldRepaint(covariant _BatteryHealthTrendPainter oldDelegate) =>
      oldDelegate.values != values ||
      oldDelegate.selectedIndex != selectedIndex ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.gridColor != gridColor;
}
