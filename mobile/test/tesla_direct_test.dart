import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ladecockpit_mobile/phone_client.dart';
import 'package:ladecockpit_mobile/tesla_direct.dart';
import 'package:ladecockpit_mobile/tesla_direct_page.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('PKCE challenge matches the RFC 7636 example and the server', () {
    expect(codeChallenge('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk'),
        'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM');
    final verifier = newCodeVerifier();
    expect(verifier.length, inInclusiveRange(43, 128));
    expect(RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(verifier), isTrue);
  });

  test('authorize URL carries client, redirect, scopes and S256 challenge', () {
    final uri = Uri.parse(teslaAuthorizeUri(
        clientId: 'cid', redirectUri: defaultTeslaRedirect, state: 'st', verifier: 'v' * 43));
    expect(uri.host, 'auth.tesla.com');
    expect(uri.queryParameters['client_id'], 'cid');
    expect(uri.queryParameters['redirect_uri'], defaultTeslaRedirect);
    expect(uri.queryParameters['scope'], teslaScopes);
    expect(uri.queryParameters['code_challenge_method'], 'S256');
    expect(uri.queryParameters['state'], 'st');
  });

  test('code is read from the redirect and the state is checked', () {
    expect(codeFromRedirect('http://localhost:8077/auth/callback?code=abc&state=st', 'st'), 'abc');
    expect(() => codeFromRedirect('http://localhost:8077/auth/callback?code=abc&state=other', 'st'),
        throwsA(isA<TeslaDirectException>()));
    expect(() => codeFromRedirect('http://localhost:8077/auth/callback?error=access_denied&state=st', 'st'),
        throwsA(isA<TeslaDirectException>()));
    expect(() => codeFromRedirect('hallo', 'st'), throwsA(isA<TeslaDirectException>()));
  });

  test('only http://localhost redirects are received by the app', () {
    expect(isLoopbackRedirect(defaultTeslaRedirect), isTrue);
    expect(isLoopbackRedirect('http://127.0.0.1:8077/cb'), isTrue);
    expect(isLoopbackRedirect('https://example.org/cb'), isFalse);
    expect(isLoopbackRedirect('ladecockpit://auth'), isFalse);
  });

  test('a charge from the history: kWh, cost and invoices', () {
    final charge = parseDirectCharge({
      'siteLocationName': 'Bergstadt, Germany',
      'chargeStartDateTime': '2026-11-20T18:00:00Z',
      'fees': [
        {'feeType': 'CHARGING', 'uom': 'kwh', 'usageBase': 30, 'usageTier2': 10.5, 'totalDue': 16.2, 'currencyCode': 'EUR'},
        {'feeType': 'PARKING', 'totalDue': 0},
      ],
      'invoices': [{'contentId': 'x'}],
    });
    expect(charge.site, 'Bergstadt, Germany');
    expect(charge.kwh, closeTo(40.5, 0.001));
    expect(charge.cost, closeTo(16.2, 0.001));
    expect(charge.invoices, 1);
  });

  group('client', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({}));

    test('signs in without a secret via the open source token URL and fetches history', () async {
      final calls = <http.Request>[];
      final mock = MockClient((request) async {
        calls.add(request);
        if (request.url.path.endsWith('/token')) {
          return http.Response(jsonEncode({'access_token': 'a1', 'refresh_token': 'r1', 'expires_in': 3600}), 200);
        }
        return http.Response(jsonEncode({
          'response': {
            'totalResults': 2,
            'data': [
              {'siteLocationName': 'A', 'chargeStartDateTime': '2026-11-01T10:00:00Z', 'fees': []},
              {'siteLocationName': 'B', 'chargeStartDateTime': '2026-11-03T10:00:00Z', 'fees': []},
            ],
          },
        }), 200);
      });
      final client = TeslaDirectClient(httpClient: mock);
      await client.write(TeslaDirectClient.clientIdKey, 'cid');
      await client.exchangeCode('code', 'verifier');
      expect(await client.signedIn, isTrue);
      expect(calls.first.url.toString(), teslaTokenUrlOpenSource);
      final form = Uri.splitQueryString(calls.first.body);
      expect(form['code_verifier'], 'verifier');
      expect(form.containsKey('client_secret'), isFalse);
      expect(form['audience'], teslaFleetBase['eu']);

      final history = await client.chargingHistory();
      expect(history.total, 2);
      expect(history.charges.map((c) => c.site), ['B', 'A']);
      expect(calls.last.headers['Authorization'], 'Bearer a1');
      expect(calls.last.url.host, 'fleet-api.prd.eu.vn.cloud.tesla.com');
    });

    test('with a secret uses the fleet-auth token URL and sends the secret', () async {
      http.Request? tokenCall;
      final mock = MockClient((request) async {
        tokenCall = request;
        return http.Response(jsonEncode({'access_token': 'a', 'refresh_token': 'r'}), 200);
      });
      final client = TeslaDirectClient(httpClient: mock);
      await client.write(TeslaDirectClient.clientIdKey, 'cid');
      await client.write(TeslaDirectClient.secretKey, 'sec');
      await client.write(TeslaDirectClient.regionKey, 'na');
      await client.exchangeCode('code', 'verifier');
      expect(tokenCall!.url.toString(), teslaTokenUrl);
      final form = Uri.splitQueryString(tokenCall!.body);
      expect(form['client_secret'], 'sec');
      expect(form['audience'], teslaFleetBase['na']);
    });

    test('a rejected request reports Tesla\'s HTTP status', () async {
      final mock = MockClient((request) async {
        if (request.url.path.endsWith('/token')) {
          return http.Response(jsonEncode({'access_token': 'a', 'refresh_token': 'r', 'expires_in': 3600}), 200);
        }
        return http.Response('{"error":"Unauthorized client"}', 403);
      });
      final client = TeslaDirectClient(httpClient: mock);
      await client.write(TeslaDirectClient.clientIdKey, 'cid');
      await client.exchangeCode('code', 'verifier');
      await expectLater(client.chargingHistory(),
          throwsA(isA<TeslaDirectException>().having((e) => e.status, 'status', 403)));
    });
  });

  group('page', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({}));

    // Ein hohes Handy, damit die ganze Seite ohne Scrollen gebaut ist.
    void tall(WidgetTester tester) {
      tester.view.physicalSize = const Size(1080, 6000);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
    }

    testWidgets('asks for the client ID before opening Tesla', (tester) async {
      tall(tester);
      var launched = false;
      await tester.pumpWidget(MaterialApp(home: TeslaDirectPage(launch: (_) async => launched = true)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('direct-sign-in')));
      await tester.pumpAndSettle();
      expect(launched, isFalse);
      expect(find.byKey(const ValueKey('direct-error')), findsOneWidget);
    });

    testWidgets('pasting the address signs in and the history is listed', (tester) async {
      tall(tester);
      Uri? opened;
      final mock = MockClient((request) async {
        if (request.url.path.endsWith('/token')) {
          return http.Response(jsonEncode({'access_token': 'a', 'refresh_token': 'r', 'expires_in': 3600}), 200);
        }
        return http.Response(jsonEncode({'response': {'totalResults': 1, 'data': [
          {'siteLocationName': 'Bergstadt, Germany', 'chargeStartDateTime': '2026-11-20T18:00:00Z',
           'fees': [{'feeType': 'CHARGING', 'usageBase': 20, 'totalDue': 8, 'currencyCode': 'EUR'}]},
        ]}}), 200);
      });
      await tester.pumpWidget(MaterialApp(home: TeslaDirectPage(
        client: TeslaDirectClient(httpClient: mock),
        launch: (uri) async { opened = uri; return true; },
        // Eine Adresse, die nicht auf das Gerät zeigt: kein Lauschen, nur Einfügen.
      )));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('direct-client-id')), 'cid');
      await tester.enterText(find.byKey(const ValueKey('direct-redirect')), 'https://example.org/cb');
      await tester.tap(find.byKey(const ValueKey('direct-sign-in')));
      await tester.pumpAndSettle();
      final state = opened!.queryParameters['state'];
      await tester.enterText(find.byKey(const ValueKey('direct-pasted')),
          'https://example.org/cb?code=c1&state=$state');
      await tester.tap(find.byKey(const ValueKey('direct-finish')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('direct-fetch')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('direct-count')), findsOneWidget);
      expect(find.text('Bergstadt, Germany'), findsOneWidget);
    });

    testWidgets('the phone-only switch needs a sign-in and sets the mode', (tester) async {
      tall(tester);
      final mode = AppMode();
      await tester.pumpWidget(MaterialApp(home: TeslaDirectPage(mode: mode, launch: (_) async => true)));
      await tester.pumpAndSettle();
      final off = tester.widget<SwitchListTile>(find.byKey(const ValueKey('phone-mode-switch')));
      expect(off.onChanged, isNull);

      FlutterSecureStorage.setMockInitialValues({'tesla_direct_refresh': 'r', 'tesla_direct_client_id': 'cid'});
      await tester.pumpWidget(MaterialApp(home: TeslaDirectPage(key: const ValueKey('again'), mode: mode)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('phone-mode-switch')));
      await tester.pumpAndSettle();
      expect(await mode.isPhone, isTrue);
      await tester.tap(find.byKey(const ValueKey('phone-mode-switch')));
      await tester.pumpAndSettle();
      expect(await mode.isPhone, isFalse);
    });
  });
}
