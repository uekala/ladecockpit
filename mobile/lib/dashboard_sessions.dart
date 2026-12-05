// Die Texte werden zur Laufzeit nachgeschlagen (tr), Widgets mit ihnen können also nicht const sein.
// ignore_for_file: prefer_const_constructors, prefer_const_literals_to_create_immutables, prefer_const_declarations, unnecessary_brace_in_string_interps
part of 'main.dart';

// Tab „Ladevorgänge“: Liste mit Filtern und Suche, Details einer Ladung, Betreiber zuordnen.

extension _DashboardSessions on _DashboardPageState {
  // Eine Ladung gilt als günstig oder teuer, wenn sie so weit (pro kWh) von deinem Durchschnitt entfernt ist.
  static const _priceToneGap = 0.03;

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
            onChanged: (value) => _update(() => _sessionSearch = value.trim()),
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
              value == 'supercharger' ? tr('Supercharger') :
              value == 'direct' ? tr('Andere Ladekarte') : value;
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
                    (value) => _update(() => _sessionMonthFilter = value)),
                  chip('network', tr('Netzwerk'), selectedNetwork,
                    {'all': tr('Alle Netzwerke'), for (final n in networks) n: networkLabel(n)},
                    (value) => _update(() => _sessionNetworkFilter = value)),
                  chip('site', tr('Standort'), selectedSite,
                    {'all': tr('Alle Standorte'), for (final site in sites) site: placeOf[site] ?? site},
                    (value) => _update(() => _sessionSiteFilter = value)),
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
                            onPressed: () => _update(() {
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
            networkValue == 'supercharger' ? tr('Supercharger') :
            networkValue == 'direct' ? session['operator']?.toString() ?? tr('Andere Ladekarte') : networkValue;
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

  Future<void> _showSessionDetails(Map<String, dynamic> session) async {
    final site = session['site']?.toString() ?? tr('Unbekannter Standort');
    final currency = session['currency']?.toString() ?? 'EUR';
    final currencySymbol = currency == 'EUR' ? '€' : currency;
    final networkValue = session['network']?.toString() ?? 'supercharger';
    final network = networkValue == 'multipass' ? tr('MultiPass')
        : networkValue == 'supercharger' ? tr('Supercharger')
        : networkValue == 'direct' ? session['operator']?.toString() ?? tr('Andere Ladekarte') : networkValue;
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

    final curveFuture = sessionId != null && !_fromCache
        ? _client.chargeCurve(sessionId) : Future<Map<String, dynamic>?>.value(null);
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
              if (networkValue == 'direct')
                Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text(tr('Mit Karte oder App eines anderen Anbieters bezahlt, nicht über Tesla. Aus der hochgeladenen Rechnung.'),
                    style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
                ),
              _detailGroup(tr('ZEITRAUM'), timingRows),
              _detailGroup(tr('ENERGIE UND KOSTEN'), costRows),
              if (sessionId != null && !_fromCache)
                FutureBuilder<Map<String, dynamic>?>(
                  future: curveFuture,
                  builder: (context, snapshot) => ChargeCurve(curve: snapshot.data),
                ),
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
}
