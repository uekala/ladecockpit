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
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

Map<String, dynamic> _standby({String source = 'learned', List<String> missing = const []}) => {
      'pct_day': 2.1,
      'kwh_day': 1.89,
      'cost_month': 25.66,
      'drain': {
        'source': source,
        'periods': source == 'too_little' ? 1 : 25,
        'need': 3,
        'wakes_day': 1.2,
        'missing': missing,
        'parts': source == 'too_little'
            ? []
            : [
                {'key': 'sentry', 'share': 0.49, 'kwh_day': 0.92, 'pct_day': 1.0, 'hours_day': 12.4},
                {'key': 'awake', 'share': 0.11, 'kwh_day': 0.2, 'pct_day': 0.23, 'hours_day': 3.9},
                {'key': 'sleep', 'share': 0.004, 'kwh_day': 0.01, 'pct_day': 0.01, 'hours_day': 7.3},
              ],
      },
    };

/// Die Auswertung in Handygröße – der Standverlust liegt weit unten und ist noch nicht gebaut.
Future<void> _openAnalysis(WidgetTester tester, Map<String, dynamic> standby) async {
  final data = jsonDecode(File('test/fixtures/dashboard_demo.json').readAsStringSync())
      as Map<String, dynamic>;
  data['standby'] = standby;
  (data['insights'] as List).insert(0, {
    'kind': 'standby',
    'text': 'Im Stand verliert dein Tesla rund 2,1 % Akku am Tag – etwa 49 % davon gehen auf den Wächter-Modus.',
    'action': {'go': 'standby'},
  });
  tester.view.physicalSize = const Size(1080, 2400);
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
  await tester.tap(find.widgetWithText(NavigationDestination, 'Auswertung').first);
  await _settle(tester);
}

void main() {
  testWidgets('the standby tip leads to the split by consumer', (tester) async {
    await _openAnalysis(tester, _standby());
    await tester.tap(find.text('Zum Standverlust').first);
    await _settle(tester);
    expect(find.text('Wofür der Strom draufgeht'), findsOneWidget);
    expect(find.byKey(const ValueKey('drain-sentry')), findsOneWidget);
    expect(find.byKey(const ValueKey('drain-awake')), findsOneWidget);
    // unter einem Prozent wird nicht gezeigt
    expect(find.byKey(const ValueKey('drain-sleep')), findsNothing);
    expect(find.text('49 % · 0,92 kWh/Tag'), findsOneWidget);
    expect(find.text('Im Stand 1,2× am Tag geweckt'), findsOneWidget);
  });

  testWidgets('without enough states the card says what is missing in Home Assistant', (tester) async {
    await _openAnalysis(tester, _standby(source: 'too_little', missing: ['sentry', 'climate', 'precondition']));
    await tester.tap(find.text('Zum Standverlust').first);
    await _settle(tester);
    expect(find.text('Wofür der Strom draufgeht'), findsNothing);
    expect(find.textContaining('nach 3 Standzeiten'), findsOneWidget);
    expect(find.text('Für die Aufteilung diese Entitäten in Home Assistant einschalten: Wächter-Modus, Klima'),
        findsOneWidget);
  });
}
