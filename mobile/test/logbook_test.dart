import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ladecockpit_mobile/main.dart';
import 'package:ladecockpit_mobile/theme/app_theme.dart';
import 'package:ladecockpit_mobile/update_check.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

const _csv = '﻿Datum;Abfahrt;Ankunft;Kilometerstand Abfahrt (km);Kilometerstand Ankunft (km);Strecke (km);Ziel;Zweck;Notiz\r\n'
    '03.11.2026;08:00;08:40;4415,6;4449,7;34,1;;;\r\n';

Future<List<String>> _open(WidgetTester tester, {num? distance}) async {
  final data = jsonDecode(File('test/fixtures/dashboard_demo.json').readAsStringSync()) as Map<String, dynamic>;
  (data['totals'] as Map<String, dynamic>)['distance'] = distance;
  final asked = <String>[];
  tester.view.physicalSize = const Size(1080, 40000);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final client = CockpitClient(
    httpClient: MockClient((request) async {
      asked.add(request.url.path);
      if (request.url.path.startsWith('/api/logbook/')) return http.Response.bytes(utf8.encode(_csv), 200);
      return http.Response(jsonEncode(data), 200, headers: {'content-type': 'application/json; charset=utf-8'});
    }),
    serverUrlProvider: () async => 'http://192.168.1.20:8077',
    passwordProvider: () async => 'secret',
  );
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.dark,
    home: DashboardPage(client: client, updates: UpdateChecker(isAndroid: false)),
  ));
  await _settle(tester);
  await tester.tap(find.widgetWithText(NavigationDestination, 'Auswertung').first);
  await _settle(tester);
  return asked;
}

void main() {
  testWidgets('with odometer readings each year has a logbook', (tester) async {
    final asked = await _open(tester, distance: 1703);
    await tester.tap(find.byKey(const ValueKey('logbook-2026')));
    await _settle(tester);
    expect(asked, contains('/api/logbook/2026.csv'));
    expect(find.text('Fahrtenbuch 2026'), findsWidgets);
    expect(find.textContaining('03.11.2026;08:00;08:40'), findsOneWidget);
  });

  testWidgets('without odometer readings there is no logbook', (tester) async {
    await _open(tester);
    expect(find.byKey(const ValueKey('logbook-2026')), findsNothing);
  });
}
