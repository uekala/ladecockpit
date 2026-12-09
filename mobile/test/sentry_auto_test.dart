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

void main() {
  testWidgets('Sentry Mode by place is shown under the standby loss and can be changed', (tester) async {
    final data = jsonDecode(File('test/fixtures/dashboard_demo.json').readAsStringSync())
        as Map<String, dynamic>;
    data['standby'] = {'pct_day': 2.1, 'kwh_day': 1.89};
    data['sentry_auto'] = {'on': false, 'zones': ['home']};
    final saved = <Map<String, dynamic>>[];
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const json = {'content-type': 'application/json; charset=utf-8'};
    final client = CockpitClient(
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/sentry-auto' && request.method == 'GET') {
          return http.Response(jsonEncode({
            'on': false, 'zones': ['home'], 'place': 'Arbeit', 'sentry': true, 'available': true,
            'known_zones': [{'id': 'zone.home', 'name': 'Home'}, {'id': 'zone.arbeit', 'name': 'Arbeit'}],
          }), 200, headers: json);
        }
        if (request.url.path == '/api/sentry-auto' && request.method == 'PUT') {
          saved.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response(jsonEncode({...saved.last, 'result': 'off'}), 200, headers: json);
        }
        return http.Response(jsonEncode(data), 200, headers: json);
      }),
      serverUrlProvider: () async => 'http://192.168.1.20:8077',
      passwordProvider: () async => 'secret',
    );
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.dark,
      home: DashboardPage(client: client, updates: UpdateChecker(isAndroid: false)),
    ));
    await _settle(tester);
    await tester.tap(find.widgetWithText(NavigationDestination, 'Statistiken').first);
    await _settle(tester);

    final row = find.byKey(const ValueKey('sentry-edit'));
    await tester.ensureVisible(row);
    await tester.pump();
    expect(find.text('Wächter-Modus je Ort: aus'), findsOneWidget);
    await tester.tap(row);
    await _settle(tester);
    expect(find.text('Das Auto steht gerade: Arbeit.'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('sentry-on')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('sentry-zone-Arbeit')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('sentry-save')));
    await _settle(tester);
    expect(saved, [
      {'on': true, 'zones': ['Home', 'Arbeit']},
    ]);
    expect(find.text('Gespeichert. Wächter-Modus ausgeschaltet'), findsOneWidget);
  });
}
