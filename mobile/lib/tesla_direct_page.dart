// Seite für den Modus „Nur Handy“: Tesla-Anmeldung (tesla_direct.dart), Umschalten und Verbindungstest.
// Die Texte werden zur Laufzeit nachgeschlagen (tr), Widgets mit ihnen können also nicht const sein.
// ignore_for_file: prefer_const_constructors, prefer_const_literals_to_create_immutables

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'l10n.dart';
import 'phone_client.dart';
import 'tesla_direct.dart';
import 'theme/app_theme.dart';

class TeslaDirectPage extends StatefulWidget {
  const TeslaDirectPage({super.key, this.client, this.launch, this.receiver, this.mode, this.store});

  /// Für Tests austauschbar.
  final TeslaDirectClient? client;
  final Future<bool> Function(Uri uri)? launch;
  final LoopbackReceiver? receiver;
  final AppMode? mode;
  final PhoneStore? store;

  @override
  State<TeslaDirectPage> createState() => _TeslaDirectPageState();
}

class _TeslaDirectPageState extends State<TeslaDirectPage> {
  late final TeslaDirectClient _client = widget.client ?? TeslaDirectClient();
  late final LoopbackReceiver _receiver = widget.receiver ?? LoopbackReceiver();
  late final AppMode _mode = widget.mode ?? AppMode();
  late final PhoneStore _store = widget.store ?? PhoneStore();
  bool _phoneMode = false;
  final _clientId = TextEditingController();
  final _secret = TextEditingController();
  final _redirect = TextEditingController(text: defaultTeslaRedirect);
  final _pasted = TextEditingController();
  String _region = 'eu';
  bool _signedIn = false;
  bool _busy = false;
  bool _waiting = false;
  String? _state;
  String? _verifier;
  String? _error;
  String? _info;
  DirectHistory? _history;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    _clientId.text = await _client.read(TeslaDirectClient.clientIdKey);
    _secret.text = await _client.read(TeslaDirectClient.secretKey);
    _redirect.text = await _client.read(TeslaDirectClient.redirectKey, defaultTeslaRedirect);
    final region = await _client.read(TeslaDirectClient.regionKey, 'eu');
    final signedIn = await _client.signedIn;
    final phoneMode = await _mode.isPhone;
    if (!mounted) return;
    setState(() {
      _phoneMode = phoneMode;
      _region = teslaFleetBase.containsKey(region) ? region : 'eu';
      _signedIn = signedIn;
    });
  }

  @override
  void dispose() {
    _receiver.close();
    _clientId.dispose();
    _secret.dispose();
    _redirect.dispose();
    _pasted.dispose();
    super.dispose();
  }

  Future<void> _saveSettings() async {
    await _client.write(TeslaDirectClient.clientIdKey, _clientId.text);
    await _client.write(TeslaDirectClient.secretKey, _secret.text);
    await _client.write(TeslaDirectClient.regionKey, _region);
    await _client.write(TeslaDirectClient.redirectKey,
        _redirect.text.trim().isEmpty ? defaultTeslaRedirect : _redirect.text);
  }

  Future<void> _signIn() async {
    if (_clientId.text.trim().isEmpty) {
      setState(() => _error = tr('Bitte zuerst die Client ID deiner Tesla-Developer-App eintragen.'));
      return;
    }
    await _saveSettings();
    final verifier = newCodeVerifier();
    final state = newCodeVerifier().substring(0, 16);
    final redirect = await _client.read(TeslaDirectClient.redirectKey, defaultTeslaRedirect);
    final url = teslaAuthorizeUri(
      clientId: _clientId.text.trim(),
      redirectUri: redirect,
      state: state,
      verifier: verifier,
      locale: appLanguage == 'en' ? 'en-US' : 'de-DE',
    );
    setState(() {
      _verifier = verifier;
      _state = state;
      _error = null;
      _info = null;
      _pasted.clear();
    });
    Future<String>? received;
    if (isLoopbackRedirect(redirect)) {
      try {
        received = _receiver.listen(redirect);
        setState(() => _waiting = true);
      } on SocketException catch (e) {
        setState(() => _info = trf('Die App kann die Weiterleitung nicht selbst annehmen ({0}). Füge die Adresse danach unten ein.', [e.message]));
      }
    }
    final launch = widget.launch ?? (uri) => launchUrl(uri, mode: LaunchMode.externalApplication);
    final opened = await launch(Uri.parse(url));
    if (!opened) {
      await _receiver.close();
      setState(() {
        _waiting = false;
        _error = tr('Der Browser ließ sich nicht öffnen.');
      });
      return;
    }
    if (received == null) return;
    try {
      final address = await received;
      await _finish(address);
    } on TimeoutException {
      if (mounted) setState(() => _info = tr('Keine Weiterleitung angekommen. Füge die Adresse aus dem Browser unten ein.'));
    } catch (e) {
      if (mounted) setState(() => _error = teslaErrorText(e));
    } finally {
      if (mounted) setState(() => _waiting = false);
    }
  }

  Future<void> _finish(String address) async {
    final state = _state;
    final verifier = _verifier;
    if (state == null || verifier == null) {
      setState(() => _error = tr('Bitte zuerst auf „Bei Tesla anmelden“ tippen.'));
      return;
    }
    setState(() => _busy = true);
    try {
      final code = codeFromRedirect(address, state);
      await _client.exchangeCode(code, verifier);
      await _receiver.close();
      if (!mounted) return;
      setState(() {
        _signedIn = true;
        _state = null;
        _verifier = null;
        _error = null;
        _info = tr('Angemeldet. Jetzt „Ladecockpit nur auf dem Handy nutzen“ einschalten oder die Verbindung testen.');
      });
    } catch (e) {
      if (mounted) setState(() => _error = teslaErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _fetch() async {
    await _saveSettings();
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      final history = await _client.chargingHistory();
      if (mounted) setState(() => _history = history);
    } catch (e) {
      if (mounted) setState(() => _error = teslaErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signOut() async {
    await _client.signOut();
    if (mounted) {
      setState(() {
        _signedIn = false;
        _history = null;
        _info = null;
        _error = null;
      });
    }
  }

  Future<void> _setPhoneMode(bool on) async {
    await _saveSettings();
    await _mode.set(on ? AppMode.phone : AppMode.server);
    if (mounted) setState(() => _phoneMode = on);
  }

  Future<void> _clearStore() async {
    await _store.clear();
    if (mounted) setState(() => _info = tr('Die auf dem Handy gespeicherten Ladungen und Rechnungen sind gelöscht.'));
  }

  Widget _label(String text) => Padding(
        padding: EdgeInsets.only(top: 18, bottom: 8),
        child: Text(text,
            style: TextStyle(
                color: AppTheme.accentGreen, fontSize: 12, letterSpacing: 1.1, fontWeight: FontWeight.w800)),
      );

  String _money(double? value, String? currency) {
    if (value == null) return '–';
    final amount = value.toStringAsFixed(2);
    final text = appLanguage == 'en' ? amount : amount.replaceAll('.', ',');
    return currency == null || currency == 'EUR' ? '$text €' : '$text $currency';
  }

  String _date(DateTime? d) {
    if (d == null) return '–';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)}.${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final history = _history;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Nur Handy (Vorschau)'))),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Container(
              padding: EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.accentTeal.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.border),
              ),
              child: Text(
                tr('Ladecockpit ohne Server: Die App meldet sich direkt bei Tesla an, holt Ladehistorie und Rechnungen und rechnet das Cockpit selbst. Es wird nur gelesen. Anmeldung und Ladungen bleiben geschützt auf diesem Handy. Ohne Server und Home Assistant fehlen Akku, Kilometerstand und alles, was einen Verlauf braucht.'),
                style: TextStyle(fontSize: 12, height: 1.4),
              ),
            ),
            _label(tr('TESLA-DEVELOPER-APP')),
            TextField(
              key: ValueKey('direct-client-id'),
              controller: _clientId,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(labelText: tr('Client ID')),
            ),
            SizedBox(height: 12),
            TextField(
              key: ValueKey('direct-secret'),
              controller: _secret,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: tr('Client Secret (optional)'),
                helperText: tr('Leer lassen für eine Tesla-„Open Source App“ (Anmeldung per PKCE).'),
                helperMaxLines: 2,
              ),
            ),
            SizedBox(height: 12),
            TextField(
              key: ValueKey('direct-redirect'),
              controller: _redirect,
              keyboardType: TextInputType.url,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: tr('Weiterleitungs-Adresse'),
                helperText: tr('Muss in der Developer-App unter „Zulässige Weiterleitungs-URI(s)“ stehen. Mit http://localhost:… nimmt die App die Anmeldung selbst an.'),
                helperMaxLines: 3,
              ),
            ),
            SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _region,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('Region')),
              items: [
                DropdownMenuItem(value: 'eu', child: Text(tr('Europa, Naher Osten, Afrika'))),
                DropdownMenuItem(value: 'na', child: Text(tr('Nordamerika, Asien-Pazifik'))),
              ],
              onChanged: (value) => setState(() => _region = value ?? 'eu'),
            ),
            _label(tr('ANMELDUNG')),
            Row(
              children: [
                Icon(_signedIn ? Icons.check_circle : Icons.cloud_off,
                    size: 18, color: _signedIn ? AppTheme.accentGreen : AppTheme.textSecondary),
                SizedBox(width: 8),
                Expanded(child: Text(_signedIn ? tr('Bei Tesla angemeldet') : tr('Nicht angemeldet'))),
                if (_signedIn)
                  TextButton(onPressed: _busy ? null : _signOut, child: Text(tr('Abmelden'))),
              ],
            ),
            SizedBox(height: 8),
            FilledButton.icon(
              key: ValueKey('direct-sign-in'),
              onPressed: _busy || _waiting ? null : _signIn,
              icon: Icon(Icons.login, size: 18),
              label: Text(_signedIn ? tr('Neu bei Tesla anmelden') : tr('Bei Tesla anmelden')),
            ),
            if (_waiting)
              Padding(
                padding: EdgeInsets.only(top: 10),
                child: Row(children: [
                  SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                  SizedBox(width: 10),
                  Expanded(child: Text(tr('Warte auf die Weiterleitung von Tesla …'),
                      style: TextStyle(fontSize: 12))),
                ]),
              ),
            if (_state != null) ...[
              SizedBox(height: 14),
              Text(tr('Landet der Browser nach der Anmeldung auf einer Fehlerseite, kopiere dessen Adresse (sie enthält „code=“) und füge sie hier ein:'),
                  style: TextStyle(color: AppTheme.textSecondary, fontSize: 12, height: 1.35)),
              SizedBox(height: 8),
              TextField(
                key: ValueKey('direct-pasted'),
                controller: _pasted,
                keyboardType: TextInputType.url,
                autocorrect: false,
                enableSuggestions: false,
                maxLines: 3,
                minLines: 1,
                decoration: InputDecoration(labelText: tr('Adresse nach der Anmeldung')),
              ),
              SizedBox(height: 8),
              OutlinedButton(
                key: ValueKey('direct-finish'),
                onPressed: _busy ? null : () => _finish(_pasted.text),
                child: Text(tr('Anmeldung abschließen')),
              ),
            ],
            _label(tr('NUR HANDY')),
            SwitchListTile(
              key: ValueKey('phone-mode-switch'),
              contentPadding: EdgeInsets.zero,
              value: _phoneMode,
              onChanged: _signedIn || _phoneMode ? _setPhoneMode : null,
              title: Text(tr('Ladecockpit nur auf dem Handy nutzen')),
              subtitle: Text(
                _signedIn || _phoneMode
                    ? tr('Das Cockpit kommt dann von Tesla statt von deinem Server. Ausschalten verbindet wieder mit dem Server.')
                    : tr('Zuerst bei Tesla anmelden.'),
                style: TextStyle(fontSize: 12, height: 1.35),
              ),
            ),
            if (!_phoneMode)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  key: ValueKey('phone-clear'),
                  onPressed: _busy ? null : _clearStore,
                  child: Text(tr('Auf dem Handy gespeicherte Ladungen löschen'), style: TextStyle(fontSize: 12)),
                ),
              ),
            _label(tr('LADEHISTORIE')),
            FilledButton.icon(
              key: ValueKey('direct-fetch'),
              onPressed: _busy || !_signedIn ? null : _fetch,
              icon: Icon(Icons.download, size: 18),
              label: Text(tr('Verbindung testen')),
            ),
            SizedBox(height: 6),
            Text(tr('Ein Abruf ist eine bezahlte Tesla-Anfrage (Bruchteil eines Cents, vom Monatsguthaben gedeckt).'),
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 12, height: 1.35)),
            if (_busy)
              Padding(padding: EdgeInsets.only(top: 14), child: LinearProgressIndicator()),
            if (_info != null)
              Padding(
                padding: EdgeInsets.only(top: 14),
                child: Text(_info!, style: TextStyle(color: AppTheme.accentGreen, fontSize: 12, height: 1.35)),
              ),
            if (_error != null)
              Padding(
                padding: EdgeInsets.only(top: 14),
                child: SelectableText(_error!,
                    key: ValueKey('direct-error'),
                    style: TextStyle(color: AppTheme.warning, fontSize: 12, height: 1.35)),
              ),
            if (history != null) ...[
              SizedBox(height: 16),
              Text(
                history.total != null && history.total! > history.charges.length
                    ? trf('{0} Ladungen bei Tesla, die neuesten {1} abgerufen.', [history.total, history.charges.length])
                    : trf('{0} Ladungen abgerufen.', [history.charges.length]),
                key: ValueKey('direct-count'),
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              SizedBox(height: 8),
              for (final charge in history.charges.take(10))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(charge.site ?? '–'),
                  subtitle: Text([
                    _date(charge.start),
                    if (charge.kwh != null)
                      '${appLanguage == 'en' ? charge.kwh!.toStringAsFixed(1) : charge.kwh!.toStringAsFixed(1).replaceAll('.', ',')} kWh',
                    if (charge.invoices > 0) tr('Rechnung vorhanden'),
                  ].join(' · ')),
                  trailing: Text(_money(charge.cost, charge.currency)),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Macht aus einer Ausnahme einen Satz, der sagt, was los ist und was hilft.
/// Meldungen von [TeslaDirectException] sind schon für Menschen geschrieben.
String teslaErrorText(Object error) {
  if (error is TeslaDirectException) return error.message;
  if (error is TimeoutException) {
    return tr('Tesla hat nicht rechtzeitig geantwortet. Bitte gleich noch einmal versuchen.');
  }
  if (error is SocketException || error is TlsException || error is HttpException) {
    return tr('Keine Verbindung zu Tesla. Bitte die Internetverbindung prüfen und erneut versuchen.');
  }
  if (error is FormatException) {
    return tr('Tesla hat unerwartet geantwortet. Bitte später erneut versuchen.');
  }
  return tr('Das hat nicht geklappt. Bitte erneut versuchen oder neu bei Tesla anmelden.');
}
