// Die Texte werden zur Laufzeit nachgeschlagen (tr), Widgets mit ihnen können also nicht const sein.
// ignore_for_file: prefer_const_constructors, prefer_const_literals_to_create_immutables, prefer_const_declarations, unnecessary_brace_in_string_interps
part of 'main.dart';

// Kleine Bausteine, die alle Tabs nutzen: Werte, Überschriften, Detailzeilen, Auswahl.

extension _DashboardCommon on _DashboardPageState {
  String _value(dynamic value, {int? digits}) {
    if (value == null) return '–';
    if (value is num && digits != null) return formatNumber(value, digits);
    if (value is double) return formatNumber(value, 1);
    if (value is int) return formatNumber(value, 0);
    if (value is Map || value is List) return '';
    return value.toString();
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
    if (key == 'network') {
      return value == 'multipass' ? tr('MultiPass') : value == 'direct' ? tr('Andere Ladekarte') : tr('Supercharger');
    }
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
}
