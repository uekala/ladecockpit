// Modus „Nur Handy“: das Dashboard-JSON aus der Tesla-Ladehistorie auf dem Handy berechnen,
// in derselben Form, die der Server unter /api/dashboard liefert (app/analytics.py), damit die
// Oberfläche dieselbe bleibt.
//
// Ohne Server und Home Assistant fehlen Akku, Kilometerstand und alles, was einen Verlauf im
// Hintergrund braucht. Berechnet wird, was allein aus den Rechnungen folgt: Monat, Monatsverlauf,
// Preis-Radar, Standorte, MultiPass, Gesamtwerte, Ladungen und einige Tipps.


const supercharger = 'supercharger';
const multipass = 'multipass';
const _minSlotSessions = 3;
const _siteRadarMin = 3;
const _siteRadarMax = 8;
const _minPriceGap = 0.02;
const multipassMinPrice = 0.50;
const usdPerDataCall = 0.002;
const monthlyCreditUsd = 10.0;

const _slotHours = [('night', 0, 6), ('morning', 6, 11), ('midday', 11, 16), ('afternoon', 16, 20), ('evening', 20, 24)];
const _slotLabels = {
  'de': [('Nachts', '0–6 Uhr'), ('Morgens', '6–11 Uhr'), ('Mittags', '11–16 Uhr'), ('Nachmittags', '16–20 Uhr'), ('Abends', '20–24 Uhr')],
  'en': [('Night', '0–6 h'), ('Morning', '6–11 h'), ('Midday', '11–16 h'), ('Afternoon', '16–20 h'), ('Evening', '20–24 h')],
};
const _months = {
  'de': ['Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember'],
  'en': ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'],
};

// Wie in app/networks.py: Tesla nennt Supercharger „Ort, Land“.
const _countries = {
  'germany', 'deutschland', 'netherlands', 'the-netherlands', 'nederland', 'belgium', 'belgique', 'belgië', 'belgie',
  'france', 'austria', 'österreich', 'osterreich', 'switzerland', 'schweiz', 'suisse', 'svizzera', 'italy', 'italia',
  'spain', 'españa', 'espana', 'portugal', 'denmark', 'danmark', 'sweden', 'sverige', 'norway', 'norge', 'finland',
  'suomi', 'poland', 'polska', 'czech-republic', 'czechia', 'česko', 'cesko', 'slovakia', 'slovensko', 'hungary',
  'magyarország', 'magyarorszag', 'slovenia', 'slovenija', 'croatia', 'hrvatska', 'luxembourg', 'luxemburg', 'ireland',
  'united-kingdom', 'uk', 'great-britain', 'england', 'scotland', 'wales', 'northern-ireland', 'iceland', 'ísland',
  'estonia', 'eesti', 'latvia', 'latvija', 'lithuania', 'lietuva', 'romania', 'românia', 'bulgaria', 'greece', 'turkey',
  'türkiye', 'turkiye', 'serbia', 'liechtenstein', 'monaco', 'andorra', 'malta', 'cyprus', 'bosnia-and-herzegovina',
  'montenegro', 'north-macedonia', 'albania', 'kosovo', 'ukraine', 'moldova', 'georgia', 'israel', 'jordan', 'morocco',
  'united-arab-emirates', 'uae', 'saudi-arabia', 'qatar', 'united-states', 'usa', 'canada', 'mexico', 'chile',
  'australia', 'new-zealand', 'japan', 'china', 'south-korea', 'korea', 'taiwan', 'hong-kong', 'singapore', 'thailand',
  'malaysia', 'philippines', 'india',
};
final _teslaWords = RegExp(r'\b(tesla|supercharger)\b', caseSensitive: false);
final _brands = RegExp(
  r'\b(enbw|ionity|fastned|allego|aral\s*pulse|bp\s*pulse|shell(?:\s*recharge)?|ewe\s*go|e\.on(?:\s*drive)?|eon drive|'
  r'vattenfall|maingau|pfalzwerke|electra|atlante|zunder|plugsurfing|wirelane|elli|qwello|chargepoint|'
  r'monta|virta|greenway|iberdrola|endesa|instavolt|osprey|gridserve|pod\s*point|totalenergies|'
  r'lidl|kaufland|aldi|stadtwerke|mobility\+|tesla\s*multipass|be\s*charge|ladenetz|innogy|easycharger)\b',
  caseSensitive: false,
);
final _hint = RegExp(r'multi\s*pass|roaming|third[\s_-]*party|partner|e-?msp|ocpi|hubject|electroverse', caseSensitive: false);
final _hintKey = RegExp(r'operator|network|provider|cpo|evse|partner|roaming|third_?party|emsp', caseSensitive: false);
final _invoiceNumber = RegExp(r'(?<![A-Za-z0-9])\d{3,5}([A-Za-z]{1,5})\d{6,}');
const _skip = {'siteLocationName', 'vin', 'contentId', 'fileName', 'sessionId', 'sessionFeeId',
  'chargeStartDateTime', 'chargeStopDateTime', 'unlatchDateTime'};
const _tiers = ['Base', 'Tier1', 'Tier2', 'Tier3', 'Tier4'];

double? _num(dynamic v) => v is num ? v.toDouble() : (v is String ? double.tryParse(v) : null);
double _round(double v, int digits) {
  final f = [1, 10, 100, 1000, 10000][digits];
  return (v * f).roundToDouble() / f;
}

String _countryKey(String text) => text.toLowerCase().trim().split(RegExp(r'\s+')).join('-');

bool looksLikeSupercharger(String? site) {
  final s = (site ?? '').trim();
  if (s.isEmpty) return false;
  if (_teslaWords.hasMatch(s)) return true;
  final i = s.lastIndexOf(',');
  return i > 0 && s.substring(0, i).trim().isNotEmpty && _countries.contains(_countryKey(s.substring(i + 1)));
}

double _feeTotal(Map fee) =>
    _num(fee['totalDue']) ?? _num(fee['netDue']) ?? _tiers.fold(0.0, (a, t) => a + (_num(fee['total$t']) ?? 0));

/// Listenpreis pro kWh und Währung aus den CHARGING-Gebühren (networks.kwh_rate).
(double, String)? _kwhRate(Map raw) {
  var usage = 0.0, cost = 0.0;
  var currency = '';
  for (final fee in (raw['fees'] as List? ?? const [])) {
    if (fee is! Map || '${fee['feeType'] ?? ''}'.toUpperCase() != 'CHARGING') continue;
    if ('${fee['uom'] ?? ''}'.toLowerCase() != 'kwh') continue;
    final kwh = _num(fee['usageBase']) ?? 0;
    if (kwh <= 0) continue;
    final rate = _num(fee['rateBase']);
    usage += kwh;
    cost += rate != null ? kwh * rate : (_num(fee['totalBase']) ?? _num(fee['totalDue']) ?? 0);
    if (currency.isEmpty) currency = '${fee['currencyCode'] ?? ''}'.toUpperCase();
  }
  return usage > 0 ? (cost / usage, currency) : null;
}

/// Netz einer Ladung (networks.classify, ohne vom Nutzer zugeordnete Betreiber).
String classifyNetwork(Map raw) {
  for (final inv in (raw['invoices'] as List? ?? const [])) {
    if (inv is! Map) continue;
    final m = _invoiceNumber.firstMatch('${inv['fileName'] ?? ''}');
    final series = m?.group(1)?.toUpperCase();
    if (series == 'MSP') return multipass;
    if (series == 'P') return supercharger;
  }
  final records = [raw, ...[for (final k in ['fees', 'invoices']) ...(raw[k] as List? ?? const []).whereType<Map>()]];
  for (final record in records) {
    for (final entry in record.entries) {
      final key = '${entry.key}';
      if (_hintKey.hasMatch(key)) return multipass;
      if (!_skip.contains(key) && entry.value is String && _hint.hasMatch(entry.value as String)) return multipass;
    }
  }
  final billing = raw['billingType'];
  if (billing != null && '$billing'.toUpperCase() != 'IMMEDIATE') return multipass;
  for (final inv in (raw['invoices'] as List? ?? const []).whereType<Map>()) {
    final type = inv['invoiceType'];
    if (type != null && '$type'.toUpperCase() != 'IMMEDIATE') return multipass;
  }
  final site = '${raw['siteLocationName'] ?? ''}';
  if (_brands.hasMatch(site)) return multipass;
  if (!looksLikeSupercharger(site)) {
    final rate = _kwhRate(raw);
    if (rate != null && rate.$2 == 'EUR' && rate.$1 > multipassMinPrice) return multipass;
  }
  return supercharger;
}

/// Eine Ladung aus der Tesla-Ladehistorie in das Format des Servers (tesla.parse_session + pricing.price_details).
Map<String, dynamic>? parseSession(Map<String, dynamic> raw) {
  final sid = '${raw['sessionId'] ?? raw['session_id'] ?? raw['id'] ?? ''}';
  if (sid.isEmpty) return null;
  var kwh = 0.0, chargeCost = 0.0, idle = 0.0, other = 0.0, listCost = 0.0, net = 0.0;
  String? currency;
  var hasCharging = false, haveRate = false, haveNet = false, creditFlag = false;
  for (final fee in (raw['fees'] as List? ?? const []).whereType<Map>()) {
    final type = '${fee['feeType'] ?? ''}'.toUpperCase();
    final total = _feeTotal(fee);
    currency ??= fee['currencyCode']?.toString();
    final n = _num(fee['netDue']);
    if (n != null) {
      net += n;
      haveNet = true;
    }
    if (type == 'CHARGING') {
      hasCharging = true;
      final ptype = '${fee['pricingType'] ?? ''}'.toUpperCase();
      creditFlag = creditFlag || ptype.contains('CREDIT') || ptype.contains('FREE');
      if ('${fee['uom'] ?? 'kwh'}'.toLowerCase() == 'kwh') {
        for (final t in _tiers) {
          final usage = _num(fee['usage$t']);
          kwh += usage ?? 0;
          final rate = _num(fee['rate$t']);
          if (usage != null && usage != 0 && rate != null) {
            listCost += usage * rate;
            haveRate = true;
          }
        }
      }
      chargeCost += total;
    } else if (type == 'PARKING' || type == 'IDLE' || type == 'CONGESTION') {
      idle += total;
    } else {
      other += total;
    }
  }
  final creditInfo = raw['credit'] is Map ? raw['credit'] as Map : const {};
  final creditKwh = _num(creditInfo['energyApplied']);
  var credit = 0.0;
  if (haveRate) {
    final c = listCost - chargeCost;
    if (c > 0.05 && (creditFlag || (creditKwh ?? 0) > 0 || c > 0.5)) credit = _round(c, 2);
  }
  final invoices = [
    for (final inv in (raw['invoices'] as List? ?? const []).whereType<Map>())
      if (inv['contentId'] != null) {'id': '${inv['contentId']}', 'name': inv['fileName'], 'type': inv['invoiceType']},
  ];
  final complete = hasCharging && kwh > 0;
  final listCostRounded = haveRate ? _round(listCost, 2) : null;
  return {
    'session_id': sid,
    'vin': raw['vin'],
    'site': (raw['siteLocationName'] as String?)?.isNotEmpty == true ? raw['siteLocationName'] : null,
    'country': raw['countryCode'],
    'start': DateTime.tryParse('${raw['chargeStartDateTime'] ?? ''}'),
    'stop': DateTime.tryParse('${raw['chargeStopDateTime'] ?? ''}'),
    'kwh': complete ? _round(kwh, 3) : null,
    'charge_cost': complete ? _round(chargeCost, 2) : null,
    'idle_fee': _round(idle, 2),
    'total': complete ? _round(chargeCost + idle + other, 2) : null,
    'currency': currency ?? 'EUR',
    'price': complete ? _round(chargeCost / kwh, 4) : null,
    'list_cost': listCostRounded,
    'list_price': complete && listCostRounded != null ? _round(listCostRounded / kwh, 4) : null,
    'credit': credit,
    'net_total': haveNet ? _round(net, 2) : null,
    'invoices': invoices,
    'network': classifyNetwork(raw),
  };
}

/// Ein Zeitpunkt in Ortszeit mit Versatz, wie der Server ihn schreibt („2026-11-10T18:18:00+01:00“).
String isoLocal(DateTime t) {
  final l = t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  final off = l.timeZoneOffset;
  final sign = off.isNegative ? '-' : '+';
  final mins = off.inMinutes.abs();
  return '${l.year}-${two(l.month)}-${two(l.day)}T${two(l.hour)}:${two(l.minute)}:${two(l.second)}'
      '$sign${two(mins ~/ 60)}:${two(mins % 60)}';
}

String _monthKey(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';

String monthLabel(String lang, String key, {bool withYear = true}) {
  final parts = key.split('-');
  final name = (_months[lang] ?? _months['en']!)[int.parse(parts[1]) - 1];
  return withYear ? '$name ${parts[0]}' : name;
}

Map<String, dynamic> _stats(List<Map<String, dynamic>> items) {
  final kwh = items.fold<double>(0, (a, i) => a + (i['kwh'] as double));
  final charge = items.fold<double>(0, (a, i) => a + ((i['charge_cost'] as double?) ?? 0));
  final total = items.fold<double>(0, (a, i) => a + (i['total'] as double));
  final idle = items.fold<double>(0, (a, i) => a + ((i['idle_fee'] as double?) ?? 0));
  final listed = items.fold<double>(0, (a, i) => a + ((i['list_cost'] as double?) ?? (i['charge_cost'] as double?) ?? 0));
  final credit = items.fold<double>(0, (a, i) => a + ((i['credit'] as double?) ?? 0));
  return {
    'sessions': items.length,
    'kwh': _round(kwh, 1),
    'cost': _round(total, 2),
    'charge_cost': _round(charge, 2),
    'idle': _round(idle, 2),
    'credit': _round(credit, 2),
    'avg_price': kwh > 0 ? _round(charge / kwh, 4) : null,
    'list_price': kwh > 0 ? _round(listed / kwh, 4) : null,
  };
}

double? _hours(Map<String, dynamic> x) {
  final a = x['start'] as DateTime?, b = x['stop'] as DateTime?;
  if (a == null || b == null) return null;
  final h = b.difference(a).inSeconds / 3600;
  return h >= 0.05 ? h : null;
}

int? _avgKw(List<Map<String, dynamic>> items) {
  var kwh = 0.0, hours = 0.0;
  for (final x in items) {
    final h = _hours(x);
    if (h == null || x['kwh'] == null) continue;
    kwh += x['kwh'] as double;
    hours += h;
  }
  return hours > 0 ? (kwh / hours).round() : null;
}

Map<String, Map<String, dynamic>> _byNetwork(List<Map<String, dynamic>> items) {
  final groups = <String, List<Map<String, dynamic>>>{};
  for (final x in items) {
    groups.putIfAbsent(x['network'] as String? ?? supercharger, () => []).add(x);
  }
  return {for (final e in groups.entries) e.key: _stats(e.value)};
}

String? _homeCountry(List<Map<String, dynamic>> sessions) {
  final counts = <String, int>{};
  for (final x in sessions) {
    final c = x['country']?.toString().toUpperCase();
    if (c != null && c.isNotEmpty) counts[c] = (counts[c] ?? 0) + 1;
  }
  if (counts.isEmpty) return null;
  final sorted = counts.entries.toList()..sort((a, b) => b.value != a.value ? b.value - a.value : b.key.compareTo(a.key));
  return sorted.first.key;
}

/// „Bergstadt, Germany“ → „Bergstadt“ für eine Ladung im Heimatland (networks.place).
String? _placeOf(String? site, String? country, String? home) {
  final s = (site ?? '').trim();
  if (s.isEmpty) return null;
  final i = s.lastIndexOf(',');
  if (i <= 0 || s.substring(0, i).trim().isEmpty || !_countries.contains(_countryKey(s.substring(i + 1)))) return s;
  if (home != null && country != null && country.toUpperCase() != home) return s;
  return s.substring(0, i).trim();
}

/// Der Ort aus einem Standortnamen, für Tipps (analytics._place).
String _shortPlace(String site) {
  final i = site.lastIndexOf(',');
  return i > 0 ? site.substring(0, i).trim() : site;
}

String _unknownSite(String lang) => lang == 'en' ? 'Unknown location' : 'Unbekannter Standort';

Map<String, dynamic> _sessionView(Map<String, dynamic> x, String lang, String? home) {
  final start = x['start'] as DateTime?, stop = x['stop'] as DateTime?;
  final h = _hours(x);
  return {
    'id': x['session_id'],
    'site': x['site'] ?? _unknownSite(lang),
    'place': _placeOf(x['site'] as String?, x['country'] as String?, home) ?? _unknownSite(lang),
    'start': start == null ? null : isoLocal(start),
    'end': stop == null ? null : isoLocal(stop),
    'kwh': x['kwh'],
    'cost': x['total'],
    'charge_cost': x['charge_cost'],
    'idle': x['idle_fee'] ?? 0.0,
    'price': x['price'],
    'list_price': x['list_price'] ?? x['price'],
    'credit': x['credit'] ?? 0.0,
    'net': x['net_total'],
    'duration_min': start != null && stop != null ? stop.difference(start).inMinutes : null,
    'avg_kw': x['kwh'] != null && h != null ? ((x['kwh'] as double) / h).round() : null,
    'typical_kw': null,
    'slow': false,
    'start_soc': null,
    'has_invoice': (x['invoices'] as List).isNotEmpty,
    'push_state': null,
    'currency': x['currency'] ?? 'EUR',
    'network': x['network'] ?? supercharger,
    'provider': null,
    'operator': null,
    'address': null,
  };
}

String _money(String lang, double v, String currency) {
  final text = v.toStringAsFixed(2);
  if (lang == 'en') return currency == 'EUR' ? '€$text' : '$text $currency';
  final de = text.replaceAll('.', ',');
  return currency == 'EUR' ? '$de €' : '$de $currency';
}

/// Das Dashboard aus den Rohdaten der Tesla-Ladehistorie. [meta] liefert setup, sync und api.
Map<String, dynamic> buildPhoneDashboard(
  List<Map<String, dynamic>> raws, {
  required DateTime now,
  String lang = 'de',
  Map<String, dynamic> setup = const {},
  Map<String, dynamic> sync = const {},
  int apiCalls = 0,
}) {
  final sessions = [for (final r in raws) parseSession(r)].whereType<Map<String, dynamic>>().toList();
  final priced = sessions.where((x) => x['kwh'] != null && x['total'] != null && x['start'] != null).toList();
  for (final x in priced) {
    x['_local'] = (x['start'] as DateTime).toLocal();
  }
  priced.sort((a, b) => (b['_local'] as DateTime).compareTo(a['_local'] as DateTime));
  final home = _homeCountry(sessions);
  final currencies = <String, int>{};
  for (final x in priced) {
    currencies[x['currency'] as String] = (currencies[x['currency'] as String] ?? 0) + 1;
  }
  final currency = currencies.isEmpty
      ? 'EUR'
      : (currencies.entries.toList()..sort((a, b) => b.value - a.value)).first.key;
  String money(double v) => _money(lang, v, currency);
  final nowLocal = now.toLocal();

  // --- Monat und Verlauf ---------------------------------------------------------------
  final byMonth = <String, List<Map<String, dynamic>>>{};
  for (final x in priced) {
    byMonth.putIfAbsent(_monthKey(x['_local'] as DateTime), () => []).add(x);
  }
  final curKey = _monthKey(nowLocal);
  final prevDate = DateTime(nowLocal.year, nowLocal.month, 0);
  final prevKey = _monthKey(prevDate);
  final cur = byMonth[curKey] ?? const <Map<String, dynamic>>[];
  final month = <String, dynamic>{
    ..._stats(cur),
    'key': curKey,
    'label': monthLabel(lang, curKey),
    'distance': null,
    'per_100': null,
    'kwh_per_100': null,
    'avg_kw': _avgKw(cur),
    'by_network': _byNetwork(cur),
    'home': null,
  };
  month['total_cost'] = month['cost'];
  final prev = _stats(byMonth[prevKey] ?? const []);
  month['prev'] = {
    'label': monthLabel(lang, prevKey, withYear: false),
    'cost': prev['cost'], 'avg_price': prev['avg_price'], 'list_price': prev['list_price'], 'sessions': prev['sessions'],
  };

  var monthly = <Map<String, dynamic>>[];
  for (var i = 0; i < 6; i++) {
    final d = DateTime(nowLocal.year, nowLocal.month - i, 1);
    final key = _monthKey(d);
    final items = byMonth[key] ?? const <Map<String, dynamic>>[];
    final st = _stats(items);
    final nets = _byNetwork(items);
    monthly.add({
      'key': key, 'label': monthLabel(lang, key, withYear: false).substring(0, 3),
      'cost': st['cost'], 'kwh': st['kwh'], 'avg_price': st['avg_price'], 'idle': st['idle'],
      'sessions': st['sessions'], 'distance': null, 'per_100': null, 'kwh_per_100': null, 'distance_cost': null,
      'multipass_cost': nets[multipass]?['cost'], 'multipass_sessions': nets[multipass]?['sessions'],
      'home_kwh': null, 'home_cost': null,
    });
  }
  monthly = monthly.reversed.toList();
  final first = monthly.indexWhere((m) => (m['sessions'] as int) > 0);
  monthly = monthly.sublist(first < 0 ? monthly.length - 1 : first);

  // --- Preis-Radar und Standorte ---------------------------------------------------------
  final overall = _stats(priced);
  final labels = _slotLabels[lang] ?? _slotLabels['en']!;
  List<Map<String, dynamic>> slotsOf(List<Map<String, dynamic>> items) => [
        for (var i = 0; i < _slotHours.length; i++)
          () {
            final (id, a, b) = _slotHours[i];
            final st = _stats(items.where((x) {
              final h = (x['_local'] as DateTime).hour;
              return a <= h && h < b;
            }).toList());
            return {
              'id': id, 'label': labels[i].$1, 'range': labels[i].$2, 'avg_price': st['list_price'],
              'sessions': st['sessions'], 'kwh': st['kwh'], 'solid': (st['sessions'] as int) >= _minSlotSessions,
            };
          }(),
      ];
  final slots = slotsOf(priced);

  final groups = <String, List<Map<String, dynamic>>>{};
  for (final x in priced) {
    groups.putIfAbsent(x['site'] as String? ?? '', () => []).add(x);
  }
  Map<String, dynamic> siteRow(String key, List<Map<String, dynamic>> v) {
    final site = key.isEmpty ? _unknownSite(lang) : key;
    final st = _stats(v);
    final nets = <String, int>{};
    for (final x in v) {
      nets[x['network'] as String] = (nets[x['network'] as String] ?? 0) + 1;
    }
    return {
      'site': site, 'sessions': st['sessions'], 'kwh': st['kwh'], 'cost': st['cost'], 'credit': st['credit'],
      'avg_price': st['list_price'], 'avg_kw': _avgKw(v),
      'network': (nets.entries.toList()..sort((a, b) => b.value - a.value)).first.key,
      'operator': null, 'address': null, 'label': _shortPlace(site),
      'site_name': key.isEmpty ? null : key, 'operator_assigned': false,
      'price_now': null, 'price_since': null,
    };
  }

  final sites = [for (final e in groups.entries) siteRow(e.key, e.value)]
    ..sort((a, b) {
      final c = (b['sessions'] as int).compareTo(a['sessions'] as int);
      return c != 0 ? c : ((a['avg_price'] as double?) ?? 9).compareTo((b['avg_price'] as double?) ?? 9);
    });
  final siteRadar = <Map<String, dynamic>>[];
  for (final e in (groups.entries.toList()..sort((a, b) => b.value.length - a.value.length))) {
    if (e.value.length < _siteRadarMin || siteRadar.length >= _siteRadarMax) continue;
    final row = siteRow(e.key, e.value);
    siteRadar.add({'site': row['label'], 'site_name': row['site_name'], 'sessions': row['sessions'],
      'avg_price': row['avg_price'], 'slots': slotsOf(e.value)});
  }

  // --- Tipps -------------------------------------------------------------------------------
  final insights = <Map<String, dynamic>>[];
  final used = slots.where((s) => (s['sessions'] as int) > 0).toList();
  final overallList = overall['list_price'] as double?;
  if (priced.length >= 4 && used.length >= 2 && overallList != null) {
    used.sort((a, b) => (a['avg_price'] as double).compareTo(b['avg_price'] as double));
    final best = used.first;
    final diff = overallList - (best['avg_price'] as double);
    if (diff >= _minPriceGap) {
      insights.add({'kind': 'slot', 'action': {'go': 'radar'}, 'text': lang == 'en'
          ? '${best['label']} (${best['range']}) is your cheapest time to charge: avg ${money(best['avg_price'] as double)}/kWh, ${money(diff)}/kWh below your average.'
          : '${best['label']} (${best['range']}) lädst du am günstigsten: Ø ${money(best['avg_price'] as double)}/kWh, ${money(diff)}/kWh unter deinem Schnitt.'});
    }
  }
  final pricedSites = sites.where((r) => r['avg_price'] != null).toList();
  if (pricedSites.length >= 2 && priced.length >= 4) {
    pricedSites.sort((a, b) => (a['avg_price'] as double).compareTo(b['avg_price'] as double));
    final lo = pricedSites.first, hi = pricedSites.last;
    if ((hi['avg_price'] as double) - (lo['avg_price'] as double) >= 0.01) {
      insights.add({'kind': 'site', 'action': {'go': 'radar', 'site': lo['site_name']}, 'text': lang == 'en'
          ? 'Cheapest location: ${lo['label']} (${money(lo['avg_price'] as double)}/kWh), most expensive: ${hi['label']} (${money(hi['avg_price'] as double)}/kWh).'
          : 'Am günstigsten lädst du in ${lo['label']} (${money(lo['avg_price'] as double)}/kWh), am teuersten in ${hi['label']} (${money(hi['avg_price'] as double)}/kWh).'});
    }
  }
  final nets = _byNetwork(priced);
  if ((overall['credit'] as double) > 0) {
    insights.add({'kind': 'credit', 'action': {'go': 'sessions'}, 'text': lang == 'en'
        ? 'Tesla credits covered ${money(overall['credit'] as double)} of your charging.'
        : 'Tesla-Gutschriften haben ${money(overall['credit'] as double)} deiner Ladungen bezahlt.'});
  }
  if ((overall['idle'] as double) > 0) {
    final n = priced.where((x) => ((x['idle_fee'] as double?) ?? 0) > 0).length;
    insights.add({'kind': 'idle', 'action': {'go': 'sessions'}, 'text': lang == 'en'
        ? 'Idle fees so far: ${money(overall['idle'] as double)} ($n ${n == 1 ? 'charge' : 'charges'}).'
        : 'Blockiergebühren bisher: ${money(overall['idle'] as double)} ($n ${n == 1 ? 'Ladung' : 'Ladungen'}).'});
  }

  // --- MultiPass -----------------------------------------------------------------------------
  Map<String, dynamic>? multipassBlock;
  final mpItems = priced.where((x) => x['network'] == multipass).toList();
  if (mpItems.isNotEmpty) {
    final byStation = <String, List<Map<String, dynamic>>>{};
    for (final x in mpItems) {
      byStation.putIfAbsent(x['site'] as String? ?? '', () => []).add(x);
    }
    String day(DateTime d) => lang == 'en'
        ? '${d.month}/${d.day}/${d.year}'
        : '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
    final stations = [
      for (final e in byStation.entries)
        () {
          final st = _stats(e.value);
          final newest = e.value.first['_local'] as DateTime;
          final oldest = e.value.last['_local'] as DateTime;
          final site = e.key.isEmpty ? _unknownSite(lang) : e.key;
          return <String, dynamic>{
            'site': site, 'operator': null, 'address': null, 'sessions': e.value.length,
            'kwh': st['kwh'], 'cost': st['cost'], 'avg_price': st['list_price'], 'avg_kw': _avgKw(e.value),
            'first': isoLocal(oldest).substring(0, 10), 'last': isoLocal(newest), 'last_label': day(newest),
            'map_url': 'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(site)}',
            'operator_source': null,
          };
        }(),
    ]..sort((a, b) => (b['last'] as String).compareTo(a['last'] as String));
    final total = _stats(mpItems);
    multipassBlock = {
      'stations': stations, 'operators': <dynamic>[], 'sessions': mpItems.length, 'kwh': total['kwh'],
      'cost': total['cost'], 'avg_price': total['list_price'],
      'text': lang == 'en'
          ? 'MultiPass has worked at ${stations.length} ${stations.length == 1 ? 'station' : 'stations'} so far.'
          : 'MultiPass hat bisher an ${stations.length} ${stations.length == 1 ? 'Station' : 'Stationen'} funktioniert.',
    };
  }

  final totals = <String, dynamic>{
    ...overall,
    'by_network': nets,
    'since': priced.isEmpty ? null : isoLocal(priced.last['_local'] as DateTime),
    'distance': null, 'distance_since': null, 'per_100': null, 'kwh_per_100': null,
  };
  final years = (priced.map((x) => (x['_local'] as DateTime).year).toSet().toList()..sort((a, b) => b - a));

  return {
    'mode': 'phone',
    'lang': lang,
    'locale': lang == 'en' ? 'en-US' : 'de-DE',
    'tz': nowLocal.timeZoneName,
    'currency': currency,
    'distance_unit': 'km',
    'generated_at': isoLocal(now),
    'setup': setup,
    'sync': sync,
    'status': {'soc': null, 'soc_source': null, 'as_of': null, 'range': null, 'floor': 10, 'target': 80,
      'target_source': 'setting', 'charging': false, 'refresh': 300},
    'forecast': null,
    'last_charge': priced.isEmpty ? null : _sessionView(priced.first, lang, home),
    'month': month,
    'monthly': monthly,
    'slots': slots,
    'tariffs': {'sites': <dynamic>[]},
    'price_changes': <dynamic>[],
    'sites': sites,
    'site_radar': siteRadar,
    'multipass': multipassBlock,
    'insights': insights,
    'compare': null,
    'projection': null,
    'battery_health': null,
    'climate': null,
    'seasons': null,
    'standby': null,
    'reconcile': null,
    'api': {'calls': apiCalls, 'by_category': {'data': apiCalls}, 'cost_usd': _round(apiCalls * usdPerDataCall, 2),
      'budget': 1500, 'credit_usd': monthlyCreditUsd},
    'totals': totals,
    'sessions': [for (final x in priced) _sessionView(x, lang, home)],
    'years': years,
    'look': 'classic',
  };
}

/// Alle Ladungen als CSV (Semikolon, deutsche Zahlen), für den Export im Modus „Nur Handy“.
String phoneCsv(List<Map<String, dynamic>> raws, {String lang = 'de'}) {
  final sessions = [for (final r in raws) parseSession(r)].whereType<Map<String, dynamic>>().toList()
    ..sort((a, b) => ((b['start'] as DateTime?) ?? DateTime(0)).compareTo((a['start'] as DateTime?) ?? DateTime(0)));
  String n(dynamic v, int d) {
    if (v is! num) return '';
    final t = v.toStringAsFixed(d);
    return lang == 'en' ? t : t.replaceAll('.', ',');
  }
  String q(String? s) => '"${(s ?? '').replaceAll('"', '""')}"';
  final header = lang == 'en'
      ? 'start;end;site;country;network;kwh;charge_cost;idle_fee;total;currency;price_per_kwh;credit;session_id'
      : 'Start;Ende;Standort;Land;Netz;kWh;Ladekosten;Blockiergebühr;Gesamt;Währung;Preis pro kWh;Gutschrift;Ladungs-ID';
  final lines = [
    header,
    for (final x in sessions)
      [
        x['start'] == null ? '' : isoLocal(x['start'] as DateTime),
        x['stop'] == null ? '' : isoLocal(x['stop'] as DateTime),
        q(x['site'] as String?), x['country'] ?? '', x['network'], n(x['kwh'], 3), n(x['charge_cost'], 2),
        n(x['idle_fee'], 2), n(x['total'], 2), x['currency'], n(x['price'], 4), n(x['credit'], 2), q(x['session_id'] as String),
      ].join(';'),
  ];
  return '﻿${lines.join('\n')}\n';
}
