// Die Texte werden zur Laufzeit nachgeschlagen (tr), Widgets mit ihnen können also nicht const sein.
// ignore_for_file: prefer_const_constructors, prefer_const_literals_to_create_immutables, prefer_const_declarations, unnecessary_brace_in_string_interps
part of 'main.dart';

// Verbindungseinstellungen und die Zeile zum Verbindungsstand.

extension _DashboardSettings on _DashboardPageState {
  // --- Bereiche ein- und ausblenden (app/areas.py) -------------------------------------------------
  // Kosten & Rechnungen, Auto & Automatik und Statistiken. Der Server speichert die Wahl für alle Geräte und
  // lässt Daten und Tipps ausgeblendeter Bereiche schon weg; ohne Angabe (älterer Server, Modus „Nur Handy“)
  // ist alles an.
  static const _areaKeys = ['costs', 'auto', 'stats'];

  bool _areaOn(String key) => _map(_data?['areas'])?[key] != false;

  /// Die Tabs, die es gerade gibt: Auswertung gehört zu den Kosten; Statistiken braucht Statistiken oder Auto.
  List<int> _visibleTabs() => [
        0,
        1,
        if (_areaOn('costs')) 2,
        if (_areaOn('stats') || _areaOn('auto')) 3,
      ];

  Future<void> _editAreas() async {
    final chosen = {for (final key in _areaKeys) key: _areaOn(key)};
    final titles = {
      'costs': tr('Kosten & Rechnungen'),
      'auto': tr('Auto & Automatik'),
      'stats': tr('Statistiken'),
    };
    final texts = {
      'costs': tr('Monatsüberblick, letzte Ladung, Auswertung mit Preis-Radar und Kostenverlauf, Kostentipps.'),
      'auto': tr('Ladefenster, Reise-Knopf, Wächter-Modus je Ort, Akku-Verlust im Stand, Wann abstecken, Vorheizen, Mehrverbrauch, Reicht es bis morgen und der Ladeplan aus dem Kalender.'),
      'stats': tr('Akku-Gesundheit, Verbrauch nach Außentemperatur, Jahreszeiten, Rekorde und Fahrverhalten.'),
    };
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(tr('Bereiche der App')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('Blende aus, was du nicht brauchst. Das Auto mit dem Akku, der nächste Ladestopp, deine Ladungen, die Exporte und die Einrichtung bleiben immer.'),
                    style: TextStyle(fontSize: 12, height: 1.35, color: AppTheme.textSecondary)),
                SizedBox(height: 6),
                for (final key in _areaKeys)
                  SwitchListTile(
                    key: ValueKey('area-$key'),
                    contentPadding: EdgeInsets.zero,
                    value: chosen[key]!,
                    onChanged: (value) => setDialogState(() => chosen[key] = value),
                    title: Text(titles[key]!, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                    subtitle: Text(texts[key]!, style: TextStyle(fontSize: 12, height: 1.3)),
                  ),
                SizedBox(height: 6),
                Text(tr('Ausblenden ändert nur die Ansicht: Automatiken (Ladelimit im Auto, Reise, Wächter) und Benachrichtigungen laufen weiter, wie sie eingestellt sind. Die Wahl gilt auch für die Web-App.'),
                    style: TextStyle(fontSize: 12, height: 1.35, color: AppTheme.textSecondary)),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(tr('Abbrechen')),
            ),
            FilledButton(
              key: ValueKey('areas-save'),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(tr('Speichern')),
            ),
          ],
        ),
      ),
    );
    if (result != true || !mounted) return;
    try {
      await _client.saveAreas(chosen);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Bereiche gespeichert'))));
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyError(error))));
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
    // Den Schalter gibt es erst, wenn der Server Mitteilungen bereithält (ab 0.60.0).
    final showNotices = _notices.supported && _data?['notices'] == true;
    final noticesBefore = await _notices.isOn;
    var notices = noticesBefore;
    final lookBefore = AppTheme.look.value;
    var look = lookBefore;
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
                    fontSize: 12,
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
                    fontSize: 12,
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
                      style: TextStyle(fontSize: 12, height: 1.35),
                    ),
                  ),
                ],
                if (showNotices || noticesBefore) ...[
                  SwitchListTile(
                    key: ValueKey('notices-switch'),
                    contentPadding: EdgeInsets.zero,
                    value: notices,
                    onChanged: (value) => setDialogState(() => notices = value),
                    title: Text(tr('Benachrichtigungen')),
                    subtitle: Text(
                      tr('Rechnungen, Hinweise und Berichte kommen direkt von dieser App statt aus Home Assistant. Sie sieht etwa alle 15 Minuten nach, beim Laden öfter.'),
                      style: TextStyle(fontSize: 12, height: 1.35),
                    ),
                  ),
                  if (noticesBefore)
                    TextButton.icon(
                      key: ValueKey('notices-kinds'),
                      onPressed: _notices.openSettings,
                      icon: Icon(Icons.tune, size: 18),
                      label: Text(tr('Arten und Töne wählen')),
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
                      style: TextStyle(fontSize: 12, height: 1.35),
                    ),
                  ),
                SizedBox(height: 16),
                Text(tr('DESIGN'),
                  style: TextStyle(
                    color: AppTheme.accentGreen,
                    fontSize: 12,
                    letterSpacing: 1.1,
                    fontWeight: FontWeight.w800,
                  )),
                SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<String>(
                    key: ValueKey('look-pick'),
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(value: lookClassic, label: Text(tr('Klassisch'))),
                      ButtonSegment(value: lookDynamic, label: Text(tr('Dynamisch'))),
                    ],
                    selected: {look},
                    onSelectionChanged: (value) => setDialogState(() => look = value.first),
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  tr('Gilt wie in der Web-App für alle Geräte mit diesem Server. Klassisch folgt hell und dunkel des Handys.'),
                  style: TextStyle(color: AppTheme.textSecondary, fontSize: 12, height: 1.35),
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
                        style: TextStyle(color: AppTheme.textSecondary, fontSize: 12, height: 1.35),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 6),
                // Prototyp für eine Handy-App ohne Server: bewusst unscheinbar, bis klar ist, ob es geht.
                TextButton.icon(
                  key: ValueKey('tesla-direct-test'),
                  style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                  onPressed: () {
                    Navigator.pop(context, false);
                    _openPhoneMode();
                  },
                  icon: Icon(Icons.phone_android_outlined, size: 16),
                  label: Text(tr('Nur Handy, ohne Server (Vorschau)'), style: TextStyle(fontSize: 12)),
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
          if (mounted) _update(() => _data = null);
        }
        // Auch unverändert an: Adresse oder Passwort können neu sein.
        if (notices || noticesBefore) await _saveNotices(notices, quiet: noticesBefore);
        if (look != lookBefore && await _saveLook(look)) {
          // Die Seite wird mit dem neuen Design neu aufgebaut und lädt dabei selbst.
          _showLook(look);
          return;
        }
        await _load();
      }
    } finally {
      urlController.dispose();
      secondUrlController.dispose();
      passwordController.dispose();
    }
  }

  /// Schaltet die eigenen Mitteilungen dieses Handys um, beim Server und auf dem Handy.
  Future<void> _saveNotices(bool on, {required bool quiet}) async {
    final messenger = ScaffoldMessenger.of(context);
    if (on && !await _notices.askPermission()) {
      messenger.showSnackBar(SnackBar(
        content: Text(tr('Android erlaubt Ladecockpit keine Benachrichtigungen.')),
        action: SnackBarAction(label: tr('Einstellungen'), onPressed: _notices.openSettings),
      ));
      return;
    }
    // Aus heißt aus, auch wenn der Server gerade nicht antwortet; er merkt es nach drei Tagen selbst.
    if (!on) await _notices.turnOff();
    try {
      final answer = await _server.switchNotices(await _notices.phoneId, on);
      final token = answer['token'];
      final after = answer['after'];
      if (on && token is String) {
        await _notices.turnOn(
            urls: await _server.noticeUrls(), token: token, after: after is int ? after : 0, quiet: quiet);
      }
    } catch (e) {
      if (on) messenger.showSnackBar(SnackBar(content: Text(connectionErrorMessage(e))));
    }
  }

  /// Speichert das Design auf dem Server (im Modus „Nur Handy“ nur auf dem Handy). False, wenn es nicht ging.
  Future<bool> _saveLook(String look) async {
    if (_client is PhoneCockpitClient) return true;
    try {
      await _client.saveLook(look);
      return true;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(connectionErrorMessage(e)),
        ));
      }
      return false;
    }
  }

  /// Die Seite für den Modus „Nur Handy“. Wechselt der Modus, gehören die alten Zahlen nicht mehr dazu.
  Future<void> _openPhoneMode() async {
    final before = await _mode.isPhone;
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TeslaDirectPage()));
    final after = await _mode.isPhone;
    if (after != before) {
      await _cache.clear();
      // Ohne Server gibt es niemanden, den das Handy fragen könnte.
      if (after && await _notices.isOn) await _saveNotices(false, quiet: true);
      if (mounted) _update(() => _data = null);
    }
    await _load();
  }

  /// Neu bei Tesla anmelden, ohne die Verbindung vorher zu trennen (etwa für die Fahrzeugdaten ab 0.58.0).
  /// Der Server beginnt die Anmeldung, die App öffnet Tesla im Browser. Zeigt die Weiterleitung auf
  /// http://localhost:…, nimmt die App sie selbst an, sonst fügt man die Adresse aus dem Browser ein.
  Future<void> _teslaSignInAgain() async {
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) => messenger.showSnackBar(SnackBar(content: Text(text)));
    final ({Uri url, String redirectUri}) start;
    try {
      start = await _client.startTeslaLogin();
    } catch (e) {
      say(connectionErrorMessage(e));
      return;
    }
    final receiver = LoopbackReceiver();
    final received = isLoopbackRedirect(start.redirectUri) ? receiver.listen(start.redirectUri) : null;
    // Kommt nichts an (Port belegt, Zeit abgelaufen), bleibt das Einfügefeld; der Fehler stört dann nicht.
    received?.ignore();
    final opened = await launchUrl(start.url, mode: LaunchMode.externalApplication);
    if (!opened || !mounted) {
      await receiver.close();
      if (!opened) say(tr('Der Browser ließ sich nicht öffnen.'));
      return;
    }
    final done = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _TeslaSignInDialog(
        client: _client, received: received, state: start.url.queryParameters['state']),
    );
    await receiver.close();
    if (done == true) {
      say(tr('Neu bei Tesla angemeldet. Der Abgleich läuft.'));
      await _load();
    }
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
          // Zusammenfassung und Datenstand stehen untereinander: nebeneinander
          // reicht der Platz auf schmalen Handys nicht für beide.
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(width: 7, height: 7, decoration: BoxDecoration(
                    color: summaryColor, shape: BoxShape.circle)),
                  SizedBox(width: 7),
                  Expanded(child: Text(summaryLabel,
                    style: TextStyle(color: summaryColor, fontSize: 12))),
                ],
              ),
              SizedBox(height: 5),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: vehicleDataColor.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(vehicleDataLabel,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: vehicleDataColor, fontSize: 12,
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
                  style: TextStyle(color: AppTheme.textSecondary, fontSize: 12, height: 1.35)),
              ),
            if (hasTeslaError)
              Padding(
                padding: EdgeInsets.only(left: 28, bottom: 5),
                child: Text(trf('Tesla-Fehler: {0}', [teslaError]),
                  style: TextStyle(color: AppTheme.warning, fontSize: 12, height: 1.35)),
              ),
            if (teslaConfigured && setup['phone_mode'] != true && _client is! PhoneCockpitClient)
              Padding(
                padding: EdgeInsets.only(left: 20, bottom: 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: ValueKey('tesla-relogin'),
                    onPressed: _teslaSignInAgain,
                    icon: Icon(Icons.login, size: 18),
                    label: Text(tr('Bei Tesla neu anmelden')),
                  ),
                ),
              ),
            if (setup['phone_mode'] == true)
              _statusLine(Icons.phone_android_outlined, tr('Modus'), tr('Nur Handy, ohne Server')),
            _statusLine(
              !haConfigured || haOk ? Icons.home_outlined : Icons.warning_amber_rounded,
              tr('Home Assistant'), haLabel, color: haColor),
            if (haHint != null)
              Padding(
                padding: EdgeInsets.only(left: 28, bottom: 5),
                child: Text(haHint,
                  style: TextStyle(color: AppTheme.textSecondary, fontSize: 12, height: 1.35)),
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
}

/// Wartet nach dem Öffnen der Tesla-Anmeldung auf die Weiterleitung oder auf die eingefügte Adresse.
class _TeslaSignInDialog extends StatefulWidget {
  const _TeslaSignInDialog({required this.client, this.received, this.state});

  final CockpitClient client;
  final Future<String>? received;

  /// Kennung dieser Anmeldung; eine kopierte Adresse einer älteren Anmeldung wird nicht übernommen.
  final String? state;

  @override
  State<_TeslaSignInDialog> createState() => _TeslaSignInDialogState();
}

class _TeslaSignInDialogState extends State<_TeslaSignInDialog> with WidgetsBindingObserver {
  final _address = TextEditingController();
  bool _busy = false;
  bool _waiting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final received = widget.received;
    if (received != null) {
      _waiting = true;
      received.then(_send, onError: (Object _) {
        if (mounted) setState(() => _waiting = false);
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _address.dispose();
    super.dispose();
  }

  // Android friert die App im Hintergrund ein, dann kommt die Weiterleitung auf localhost nicht an
  // (im Browser: ERR_CONNECTION_TIMED_OUT). Wer die Adresse dort kopiert hat, muss beim Zurückwechseln
  // nichts mehr tun: Die App nimmt sie aus der Zwischenablage, wenn sie zur Anmeldung passt.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    // Kurz warten: Ist die Weiterleitung doch noch angekommen, hat sie Vorrang.
    Future<void>.delayed(Duration(milliseconds: 600), () => _fromClipboard(quiet: true));
  }

  Future<void> _fromClipboard({bool quiet = false}) async {
    if (!mounted || _busy) return;
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim() ?? '';
    if (!mounted || _busy) return;
    if (!looksLikeTeslaRedirect(text, state: widget.state)) {
      if (!quiet) setState(() => _error = tr('In der Zwischenablage ist keine Adresse mit Code.'));
      return;
    }
    _address.text = text;
    await _send(text);
  }

  Future<void> _send(String address) async {
    if (!mounted || _busy) return;
    if (address.trim().isEmpty) {
      setState(() => _error = tr('Bitte die Adresse aus dem Browser einfügen.'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.client.finishTeslaLogin(address);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _waiting = false;
          _error = connectionErrorMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final small = TextStyle(color: AppTheme.textSecondary, fontSize: 13, height: 1.35);
    return AlertDialog(
      title: Text(tr('Bei Tesla neu anmelden')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('Melde dich im Browser bei Tesla an und setze alle Häkchen, auch Fahrzeugdaten.')),
            SizedBox(height: 12),
            if (_waiting || _busy)
              Row(children: [
                SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                SizedBox(width: 10),
                Expanded(child: Text(
                  _busy ? tr('Verbinde mit Tesla …') : tr('Warte auf die Rückkehr vom Browser …'),
                  style: small)),
              ]),
            if (_waiting || _busy) SizedBox(height: 12),
            Text(tr('Zeigt der Browser danach „Website nicht erreichbar“: oben auf die Adresse tippen, sie kopieren und zur App zurückwechseln. Die App übernimmt sie dann selbst.'),
              style: small),
            SizedBox(height: 8),
            TextField(
              key: ValueKey('tesla-relogin-address'),
              controller: _address,
              enabled: !_busy,
              decoration: InputDecoration(
                labelText: tr('Adresse oder Code'),
                hintText: 'http://localhost:8077/auth/callback?code=…',
                suffixIcon: IconButton(
                  key: ValueKey('tesla-relogin-paste'),
                  tooltip: tr('Aus der Zwischenablage einfügen'),
                  icon: Icon(Icons.content_paste),
                  onPressed: _busy ? null : () => _fromClipboard(),
                ),
              ),
            ),
            if (_error != null)
              Padding(
                padding: EdgeInsets.only(top: 10),
                child: Text(_error!, style: TextStyle(color: AppTheme.warning, fontSize: 13)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: Text(tr('Abbrechen')),
        ),
        FilledButton(
          key: ValueKey('tesla-relogin-send'),
          onPressed: _busy ? null : () => _send(_address.text),
          child: Text(tr('Verbinden')),
        ),
      ],
    );
  }
}

/// Wahr für die Adresse, auf die Tesla nach der Anmeldung weiterleitet (…?code=…&state=…).
/// Mit [state] nur, wenn sie zu genau dieser Anmeldung gehört.
bool looksLikeTeslaRedirect(String text, {String? state}) {
  final uri = Uri.tryParse(text.trim());
  if (uri == null || !uri.hasScheme || uri.queryParameters['code']?.isNotEmpty != true) return false;
  return state == null || state.isEmpty || uri.queryParameters['state'] == state;
}
