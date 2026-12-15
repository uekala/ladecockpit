import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ladecockpit_mobile/app_lock.dart';
import 'package:ladecockpit_mobile/main.dart';
import 'package:ladecockpit_mobile/phone_notices.dart';
import 'package:ladecockpit_mobile/theme/app_theme.dart';
import 'package:ladecockpit_mobile/update_check.dart';
import 'package:material_ui/material_ui.dart';

const _id = '0123456789abcdef0123456789abcdef';

/// Die Android-Seite, nachgestellt.
class _Phone {
  _Phone(WidgetTester tester, {this.allowed = true, this.target}) {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(PhoneNotices.channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'isOn':
          return on;
        case 'askPermission':
          return allowed;
        case 'takeTarget':
          final value = target;
          target = null;
          return value;
        case 'turnOn':
          on = true;
        case 'turnOff':
          on = false;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(PhoneNotices.channel, null));
  }

  final bool allowed;
  String? target;
  bool on = false;
  final calls = <MethodCall>[];

  List<Map<dynamic, dynamic>> get turnedOn =>
      [for (final call in calls) if (call.method == 'turnOn') call.arguments as Map<dynamic, dynamic>];
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

/// Öffnet das Cockpit; gibt die Anfragen zum Umschalten zurück.
Future<List<Map<String, dynamic>>> _open(WidgetTester tester, {bool server = true}) async {
  FlutterSecureStorage.setMockInitialValues({});
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final data = jsonDecode(File('test/fixtures/dashboard_demo.json').readAsStringSync()) as Map<String, dynamic>;
  final switched = <Map<String, dynamic>>[];
  const headers = {'content-type': 'application/json; charset=utf-8'};
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.dark,
    home: DashboardPage(
      client: CockpitClient(
        httpClient: MockClient((request) async {
          if (request.url.path == '/api/notices') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            switched.add(body);
            return http.Response(jsonEncode({
              'enabled': body['enabled'],
              if (body['enabled'] == true) ...{'token': 'schluessel', 'after': 4},
            }), 200, headers: headers);
          }
          return http.Response(jsonEncode({...data, if (server) 'notices': true}), 200, headers: headers);
        }),
        serverUrlProvider: () async => 'http://192.168.1.20:8077/',
        passwordProvider: () async => 'secret',
      ),
      updates: UpdateChecker(isAndroid: false),
      lock: AppLock(deviceSupported: () async => false, authenticate: (_) async => false),
      notices: PhoneNotices(supported: true, phoneId: () async => _id),
    ),
  ));
  await _settle(tester);
  return switched;
}

Future<void> _save(WidgetTester tester, {required bool toggle}) async {
  await tester.tap(find.byTooltip('Verbindung').first);
  await _settle(tester);
  if (toggle) {
    await tester.ensureVisible(find.byKey(const ValueKey('notices-switch')));
    await tester.tap(find.byKey(const ValueKey('notices-switch')));
    await _settle(tester);
  }
  await tester.tap(find.text('Speichern & verbinden'));
  await _settle(tester);
}

void main() {
  testWidgets('the phone takes over, keeps its key fresh and hands back', (tester) async {
    final phone = _Phone(tester);
    final switched = await _open(tester);
    await _save(tester, toggle: true);
    expect(phone.on, isTrue);
    expect(switched.single, {'phone': _id, 'enabled': true});
    expect(phone.turnedOn.single['urls'], ['http://192.168.1.20:8077']);
    expect(phone.turnedOn.single['token'], 'schluessel');
    expect(phone.turnedOn.single['after'], 4);
    expect(phone.turnedOn.single['quiet'], isFalse);

    // Speichern ohne Änderung: Adresse oder Passwort können neu sein, also still erneuern.
    await _save(tester, toggle: false);
    expect(phone.turnedOn.last['quiet'], isTrue);

    await _save(tester, toggle: true);
    expect(phone.on, isFalse);
    expect(switched.last, {'phone': _id, 'enabled': false});
  });

  testWidgets('without permission nothing changes', (tester) async {
    final phone = _Phone(tester, allowed: false);
    final switched = await _open(tester);
    await _save(tester, toggle: true);
    expect(phone.on, isFalse);
    expect(switched, isEmpty);
  });

  testWidgets('an older server shows no switch', (tester) async {
    _Phone(tester);
    await _open(tester, server: false);
    await tester.tap(find.byTooltip('Verbindung').first);
    await _settle(tester);
    expect(find.byKey(const ValueKey('notices-switch')), findsNothing);
  });

  testWidgets('a tapped notice opens its place', (tester) async {
    _Phone(tester, target: 'sessions');
    await _open(tester);
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, 1);
  });

  test('only addresses the app itself would use reach the background check', () async {
    CockpitClient client(String url, String second) => CockpitClient(
        serverUrlProvider: () async => url, secondUrlProvider: () async => second);
    expect(await client('https://lc.example.ts.net/', 'http://192.168.1.20:8077').noticeUrls(),
        ['http://192.168.1.20:8077', 'https://lc.example.ts.net']);
    expect(await client('http://example.com:8077', '').noticeUrls(), isEmpty);
  });
}
