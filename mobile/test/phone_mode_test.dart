import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ladecockpit_mobile/phone_client.dart';
import 'package:ladecockpit_mobile/phone_dashboard.dart';
import 'package:ladecockpit_mobile/tesla_direct.dart';

List<Map<String, dynamic>> _raws() =>
    (jsonDecode(File('test/fixtures/tesla_history_raw.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('parsing like the server', () {
    test('kWh, cost, list price and invoice', () {
      final s = parseSession(_raws()[0])!;
      expect(s['kwh'], 20.0);
      expect(s['charge_cost'], 9.0);
      expect(s['total'], 9.0);
      expect(s['price'], 0.45);
      expect(s['list_price'], 0.45);
      expect(s['network'], supercharger);
      expect((s['invoices'] as List).single['id'], 'content-0');
    });

    test('idle fee counts in the total, not in the price', () {
      final s = parseSession(_raws()[2])!;
      expect(s['idle_fee'], 2.5);
      expect(s['total'], closeTo((s['charge_cost'] as double) + 2.5, 0.001));
    });

    test('a Tesla credit keeps the list price', () {
      final s = parseSession(_raws()[4])!;
      expect(s['credit'], 5.0);
      expect(s['list_price'], 0.45);
      expect((s['price'] as double) < 0.45, isTrue);
    });

    test('MultiPass by invoice series, brand and price', () {
      expect(classifyNetwork(_raws()[3]), multipass);
      expect(classifyNetwork({'siteLocationName': 'EnBW Ladepark', 'fees': []}), multipass);
      expect(classifyNetwork({
        'siteLocationName': 'Brunnenhausstr. 46, Neustadt',
        'fees': [{'feeType': 'CHARGING', 'uom': 'kwh', 'usageBase': 10, 'rateBase': 0.69, 'currencyCode': 'EUR'}],
      }), multipass);
      expect(classifyNetwork({
        'siteLocationName': 'Bergstadt, Germany',
        'fees': [{'feeType': 'CHARGING', 'uom': 'kwh', 'usageBase': 10, 'rateBase': 0.69, 'currencyCode': 'EUR'}],
      }), supercharger);
      expect(looksLikeSupercharger('Seestadt - Center, Germany'), isTrue);
      expect(looksLikeSupercharger('Brunnenhausstr. 46, Neustadt'), isFalse);
    });
  });

  group('dashboard', () {
    final d = buildPhoneDashboard(_raws(), now: DateTime.utc(2026, 12, 7, 12));

    test('has the parts the app shows', () {
      expect(d['mode'], 'phone');
      expect((d['sessions'] as List).length, 8);
      expect(d['last_charge']['id'], 's0');
      expect(d['month']['key'], '2026-12');
      expect(d['month']['sessions'], 1);
      expect(d['totals']['sessions'], 8);
      expect((d['slots'] as List).length, 5);
      expect(d['multipass']['sessions'], 1);
      expect(d['years'], [2026]);
      expect(d['status']['soc'], isNull);
      expect(d['status']['refresh'], 300);
    });

    test('a home-country Supercharger is shown by its town', () {
      final s = (d['sessions'] as List).first as Map;
      expect(s['place'], 'Bergstadt');
      final nl = (d['sessions'] as List).firstWhere((s) => (s['site'] as String).contains('Amsterdam'));
      expect(nl['place'], 'Amsterdam, Netherlands');
    });

    test('totals add up and the month history starts at the first charge', () {
      final sum = (d['sessions'] as List).fold<double>(0, (a, s) => a + (s['cost'] as num));
      expect(d['totals']['cost'], closeTo(sum, 0.01));
      expect((d['monthly'] as List).last['key'], '2026-12');
      expect((d['monthly'] as List).first['sessions'], greaterThan(0));
    });

    test('Bergstadt with four charges gets its own radar', () {
      final radar = d['site_radar'] as List;
      expect(radar.map((r) => r['site_name']), contains('Bergstadt, Germany'));
    });

    test('survives a JSON round trip', () {
      expect(jsonDecode(jsonEncode(d)), isA<Map>());
    });

    test('English labels', () {
      final en = buildPhoneDashboard(_raws(), now: DateTime.utc(2026, 12, 7, 12), lang: 'en');
      expect(en['month']['label'], 'December 2026');
      expect((en['slots'] as List).first['label'], 'Night');
    });

    test('CSV has a header and one line per charge', () {
      final csv = phoneCsv(_raws());
      final lines = csv.trim().split('\n');
      expect(lines.length, 9);
      expect(csv, startsWith('﻿Start;'));
    });
  });

  group('client', () {
    late Directory tmp;
    setUp(() async {
      FlutterSecureStorage.setMockInitialValues({});
      tmp = await Directory.systemTemp.createTemp('nur-handy');
    });
    tearDown(() => tmp.delete(recursive: true));

    Future<TeslaDirectClient> signedIn(MockClient mock) async {
      final tesla = TeslaDirectClient(httpClient: mock);
      await tesla.write(TeslaDirectClient.clientIdKey, 'cid');
      await tesla.exchangeCode('code', 'verifier');
      return tesla;
    }

    test('syncs once, keeps the charges and does not ask Tesla again within the hour', () async {
      var historyCalls = 0;
      final mock = MockClient((request) async {
        if (request.url.path.endsWith('/token')) {
          return http.Response(jsonEncode({'access_token': 'a', 'refresh_token': 'r', 'expires_in': 3600}), 200);
        }
        if (request.url.path.contains('/invoice/')) return http.Response.bytes([37, 80, 68, 70], 200);
        historyCalls++;
        return http.Response(jsonEncode({'response': {'totalResults': 8, 'data': _raws()}}), 200);
      });
      var now = DateTime.utc(2026, 12, 7, 12);
      final client = PhoneCockpitClient(
        tesla: await signedIn(mock),
        store: PhoneStore(directory: () async => tmp),
        clock: () => now,
      );
      final first = await client.dashboard();
      expect((first['sessions'] as List).length, 8);
      expect(first['setup']['tesla_connected'], isTrue);
      expect(first['api']['calls'], 1);
      expect(historyCalls, 1);

      now = now.add(const Duration(minutes: 30));
      await client.dashboard();
      expect(historyCalls, 1, reason: 'no new Tesla request within the hour');

      client.wantFresh = true;
      final again = await client.dashboard();
      expect(historyCalls, 2, reason: 'pull to refresh asks Tesla after a few minutes');
      expect((again['sessions'] as List).length, 8, reason: 'no duplicates');

      final pdf = await client.invoicePdf('s0');
      expect(pdf, [37, 80, 68, 70]);
      expect(await client.invoicePdf('s0'), [37, 80, 68, 70]);
      expect(await client.csvExport(), contains('Bergstadt'));
    });

    test('a Tesla error is kept and shown, the stored charges stay', () async {
      var fail = false;
      final mock = MockClient((request) async {
        if (request.url.path.endsWith('/token')) {
          return http.Response(jsonEncode({'access_token': 'a', 'refresh_token': 'r', 'expires_in': 3600}), 200);
        }
        if (fail) return http.Response('{"error":"Unauthorized client"}', 403);
        return http.Response(jsonEncode({'response': {'data': _raws()}}), 200);
      });
      var now = DateTime.utc(2026, 12, 7, 12);
      final client = PhoneCockpitClient(
        tesla: await signedIn(mock), store: PhoneStore(directory: () async => tmp), clock: () => now);
      await client.dashboard();
      fail = true;
      now = now.add(const Duration(hours: 2));
      final d = await client.dashboard();
      expect(d['sync']['error'], contains('403'));
      expect((d['sessions'] as List).length, 8);
    });

    test('without a Tesla sign-in nothing is requested', () async {
      final mock = MockClient((request) async => fail('no request expected'));
      final client = PhoneCockpitClient(
        tesla: TeslaDirectClient(httpClient: mock), store: PhoneStore(directory: () async => tmp));
      final d = await client.dashboard();
      expect(d['setup']['tesla_connected'], isFalse);
      expect(d['sessions'], isEmpty);
    });
  });
}
