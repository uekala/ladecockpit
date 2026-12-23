// Die Texte werden zur Laufzeit nachgeschlagen (tr), Widgets mit ihnen können also nicht const sein.
// ignore_for_file: prefer_const_constructors, prefer_const_literals_to_create_immutables, prefer_const_declarations, unnecessary_brace_in_string_interps
part of 'main.dart';

// Rechnungen, Monats- und Jahresberichte, CSV und Datensicherung teilen oder ansehen.

extension _DashboardExports on _DashboardPageState {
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

  static Future<XFile?> _pickBackupFile() => openFile(acceptedTypeGroups: [
        XTypeGroup(
          label: 'ZIP',
          extensions: ['zip'],
          // Manche Dateiablagen auf Android melden eine ZIP-Datei nur unter einem der anderen Namen.
          mimeTypes: ['application/zip', 'application/x-zip-compressed', 'application/octet-stream'],
          uniformTypeIdentifiers: ['public.zip-archive'],
        ),
      ]);

  /// Eine Sicherung vom Handy auswählen und nach einer Rückfrage auf dem Server einspielen.
  Future<void> _restoreBackup() async {
    if (_restoring) return;
    try {
      final file = await (widget.pickBackup ?? _pickBackupFile)();
      if (file == null || !mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          icon: Icon(Icons.warning_amber_rounded, color: Theme.of(dialogContext).colorScheme.error),
          title: Text(tr('Sicherung einspielen?')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(file.name, style: TextStyle(fontWeight: FontWeight.w700)),
                SizedBox(height: 10),
                Text(tr('Ladehistorie, Messwerte und Einstellungen auf deinem Server werden durch den Stand aus dieser Datei ersetzt. Was danach dazugekommen ist, geht verloren. Das lässt sich nicht rückgängig machen.')),
                SizedBox(height: 10),
                Text(tr('Im Zweifel vorher unter „Datensicherung“ den jetzigen Stand speichern. Die Tesla-Anmeldung bleibt erhalten.'),
                  style: TextStyle(fontSize: 13, color: AppTheme.textSecondary)),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(tr('Abbrechen')),
            ),
            FilledButton(
              key: ValueKey('backup-restore-confirm'),
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(dialogContext).colorScheme.error,
                foregroundColor: Theme.of(dialogContext).colorScheme.onError,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(tr('Ersetzen')),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      _update(() => _restoring = true);
      final result = await _client.restoreBackup(await file.readAsBytes());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trf('Sicherung eingespielt: {0} Ladungen, {1} Rechnungen.',
            [result['sessions'] ?? 0, result['invoices'] ?? 0]))),
      );
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(error))),
      );
    } finally {
      if (mounted && _restoring) _update(() => _restoring = false);
    }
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
                                style: TextStyle(fontSize: 12, letterSpacing: 1.1,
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

  /// Ohne [period] alle Ladungen, mit [period] (JJJJ oder JJJJ-MM) das Fahrtenbuch dieses Zeitraums.
  Future<void> _showCsvExport({String? period}) async {
    try {
      final csv = period == null ? await _client.csvExport() : await _client.logbookCsv(period);
      if (!mounted) return;
      final rows = LineSplitter().convert(csv.replaceFirst('\ufeff', ''));
      final preview = rows.take(8).join('\n');
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(period == null ? tr('CSV-Export') : trf('Fahrtenbuch {0}', [period])),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: SelectableText(
                trf('{0}{1} Zeilen insgesamt', [rows.length > 8 ? '$preview\n…\n' : '$preview\n', rows.length]),
                style: TextStyle(fontFamily: 'monospace', fontSize: 12),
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
                final file = File(period == null ? '${directory.path}/ladecockpit-sessions.csv'
                    : '${directory.path}/${tr('ladecockpit-fahrtenbuch')}-$period.csv');
                await file.writeAsString(csv, encoding: utf8, flush: true);
                if (!dialogContext.mounted) return;
                Navigator.pop(dialogContext);
                await SharePlus.instance.share(
                  ShareParams(
                    files: [XFile(file.path, mimeType: 'text/csv')],
                    text: period == null ? tr('Ladecockpit – Ladevorgänge als CSV')
                        : trf('Ladecockpit – Fahrtenbuch {0}', [period]),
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
        // Im Modus „Nur Handy“ gibt es keinen Server, auf dem man etwas einspielen könnte.
        if (_data?['mode'] != 'demo' && _client is! PhoneCockpitClient)
          Card(
            child: ListTile(
              key: ValueKey('backup-restore'),
              contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 5),
              leading: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: AppTheme.accentTeal.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(Icons.settings_backup_restore, color: AppTheme.accentTeal),
              ),
              title: Text(tr('Sicherung einspielen'),
                style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(_restoring
                  ? tr('Wird eingespielt …')
                  : tr('Den Stand aus einer gespeicherten Sicherung wiederherstellen')),
              trailing: _restoring
                  ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : Icon(Icons.chevron_right, color: AppTheme.textSecondary),
              onTap: _restoring ? null : _restoreBackup,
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
        // Fahrtenbuch: nur, wenn Ladecockpit den Kilometerstand kennt.
        if (_map(_data?['totals'])?['distance'] != null)
          for (final year in years)
            Card(
              child: ListTile(
                key: ValueKey('logbook-$year'),
                contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 5),
                leading: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppTheme.accentTeal.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(Icons.route_outlined, color: AppTheme.accentTeal),
                ),
                title: Text(trf('Fahrtenbuch {0}', [year]),
                  style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(tr('Jede Fahrt aus dem Kilometerstand, mit Spalten für Ziel und Zweck (CSV)')),
                trailing: Icon(Icons.chevron_right, color: AppTheme.textSecondary),
                onTap: () => _showCsvExport(period: '$year'),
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
    // Ohne Server gibt es keine Seitenbilder: die PDF selbst öffnen oder teilen.
    if (_client is PhoneCockpitClient) return _shareInvoicePdf(sessionId, site);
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
                                style: TextStyle(fontSize: 12, letterSpacing: 1.1,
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
}
