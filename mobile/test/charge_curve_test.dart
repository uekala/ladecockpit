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

final _curve = {
  'points': [
    for (var i = 0; i <= 20; i++) {'min': i.toDouble(), 'kw': i < 3 ? 40.0 * i : 120.0 - i * 3, 'soc': 20 + i * 2},
  ],
  'peak_kw': 111, 'avg_kw': 92, 'start_soc': 20, 'end_soc': 60, 'source': 'own',
};

Future<List<String>> _openFirstSession(WidgetTester tester, {Map<String, dynamic>? curve}) async {
  final data = jsonDecode(File('test/fixtures/dashboard_demo.json').readAsStringSync()) as Map<String, dynamic>;
  final asked = <String>[];
  tester.view.physicalSize = const Size(1080, 6000);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final client = CockpitClient(
    httpClient: MockClient((request) async {
      asked.add(request.url.path);
      if (request.url.path.endsWith('/curve')) {
        return curve == null ? http.Response('{"detail": "No such session."}', 404)
            : http.Response(jsonEncode(curve), 200, headers: {'content-type': 'application/json'});
      }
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
  await tester.tap(find.widgetWithText(NavigationDestination, 'Ladevorgänge').first);
  await _settle(tester);
  final first = (data['sessions'] as List).first as Map;
  await tester.tap(find.text(first['site'].toString()).first);
  await _settle(tester);
  return asked;
}

void main() {
  testWidgets('the session details show the charging curve', (tester) async {
    final asked = await _openFirstSession(tester, curve: _curve);
    expect(asked.where((p) => p.endsWith('/curve')), hasLength(1));
    expect(find.byKey(const ValueKey('charge-curve')), findsOneWidget);
    expect(find.text('Spitze 111 kW · Ø 92 kW · 20–60 %'), findsOneWidget);
  });

  testWidgets('without a curve the details stay as they were', (tester) async {
    await _openFirstSession(tester);
    expect(find.byKey(const ValueKey('charge-curve')), findsNothing);
    expect(find.text('ENERGIE UND KOSTEN'), findsOneWidget);
  });
}
