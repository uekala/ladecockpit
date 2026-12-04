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

/// Öffnet das Cockpit mit den Demodaten und den Gesamtwerten, die der Test vorgibt, und klappt „Gesamt“ auf.
Future<void> _openTotals(WidgetTester tester, Map<String, dynamic> totals) async {
  final data = jsonDecode(File('test/fixtures/dashboard_demo.json').readAsStringSync())
      as Map<String, dynamic>;
  (data['totals'] as Map<String, dynamic>).addAll(totals);
  tester.view.physicalSize = const Size(1080, 30000);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final client = CockpitClient(
    httpClient: MockClient((request) async => http.Response(jsonEncode(data), 200,
        headers: {'content-type': 'application/json; charset=utf-8'})),
    serverUrlProvider: () async => 'http://192.168.1.20:8077',
    passwordProvider: () async => 'secret',
  );
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.dark,
    home: DashboardPage(client: client, updates: UpdateChecker(isAndroid: false)),
  ));
  await _settle(tester);
  await tester.tap(find.widgetWithText(ExpansionTile, 'Gesamt'));
  await _settle(tester);
}

void main() {
  testWidgets('the totals card shows the distance driven and the cost per 100 km', (tester) async {
    await _openTotals(tester, {'distance': 4512, 'per_100': 6.86, 'kwh_per_100': 18.1, 'distance_since': null});
    expect(find.text('Gefahrene Strecke'), findsOneWidget);
    expect(find.text('4.512 km'), findsOneWidget);
    expect(find.text('6,86 €/100 km'), findsOneWidget);
    expect(find.text('18,1 kWh/100 km'), findsOneWidget);
    expect(find.text('Strecke gemessen seit'), findsNothing);
  });

  testWidgets('a later start of the odometer readings is shown', (tester) async {
    await _openTotals(tester, {'distance': 812, 'per_100': 5.4, 'kwh_per_100': 16.0,
      'distance_since': '2026-10-20T08:00:00+02:00'});
    expect(find.text('Strecke gemessen seit'), findsOneWidget);
    expect(find.text('812 km'), findsOneWidget);
  });

  testWidgets('without odometer readings the card stays as before', (tester) async {
    await _openTotals(tester, {'distance': null, 'per_100': null, 'kwh_per_100': null, 'distance_since': null});
    expect(find.text('Gefahrene Strecke'), findsNothing);
    expect(find.text('Durchschnittspreis'), findsWidgets);   // die Karte ist offen
  });
}
