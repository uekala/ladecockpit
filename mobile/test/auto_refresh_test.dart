import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ladecockpit_mobile/main.dart';
import 'package:ladecockpit_mobile/theme/app_theme.dart';
import 'package:ladecockpit_mobile/update_check.dart';
import 'package:material_ui/material_ui.dart';

/// Öffnet das Cockpit mit den Demodaten; zählt, wie oft das Dashboard abgefragt wurde.
Future<List<http.Request>> _open(WidgetTester tester, Map<String, dynamic> data) async {
  final requests = <http.Request>[];
  final client = CockpitClient(
    httpClient: MockClient((request) async {
      requests.add(request);
      return http.Response(jsonEncode(data), 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    }),
    serverUrlProvider: () async => 'http://192.168.1.20:8077',
    passwordProvider: () async => 'secret',
  );
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.dark,
    home: DashboardPage(client: client, updates: UpdateChecker(isAndroid: false)),
  ));
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
  return requests;
}

Map<String, dynamic> _demo() => jsonDecode(File('test/fixtures/dashboard_demo.json').readAsStringSync())
    as Map<String, dynamic>;

int _dashboardCalls(List<http.Request> requests) =>
    requests.where((request) => request.url.path.endsWith('/api/dashboard')).length;

void main() {
  test('refresh interval follows the server and falls back to the charging state', () {
    expect(refreshInterval({'status': {'refresh': 10}}), const Duration(seconds: 10));
    expect(refreshInterval({'status': {'refresh': 30, 'charging': true}}), const Duration(seconds: 30));
    expect(refreshInterval({'status': {'charging': true}}), const Duration(seconds: 10));
    expect(refreshInterval({'status': {'charging': false}}), const Duration(seconds: 30));
    expect(refreshInterval({'status': {'refresh': 1}}), const Duration(seconds: 30));
    expect(refreshInterval(null), const Duration(seconds: 30));
  });

  testWidgets('while charging the cockpit reloads every 10 seconds without a spinner', (tester) async {
    final requests = await _open(tester, _demo());
    expect(_dashboardCalls(requests), 1);

    await tester.pump(const Duration(seconds: 10));
    expect(find.text('Daten werden aktualisiert'), findsNothing);
    await tester.pump(const Duration(milliseconds: 250));
    expect(_dashboardCalls(requests), 2);

    await tester.pump(const Duration(milliseconds: 10500));
    expect(_dashboardCalls(requests), 3);
  });

  testWidgets('without charging it waits 30 seconds and pauses in the background', (tester) async {
    final data = _demo();
    final status = data['status'] as Map<String, dynamic>;
    status['charging'] = false;
    status['refresh'] = 30;
    final requests = await _open(tester, data);
    expect(_dashboardCalls(requests), 1);

    await tester.pump(const Duration(seconds: 20));
    expect(_dashboardCalls(requests), 1);
    await tester.pump(const Duration(seconds: 10));
    await tester.pump(const Duration(milliseconds: 250));
    expect(_dashboardCalls(requests), 2);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 90));
    expect(_dashboardCalls(requests), 2);

    // Zurück aus dem Hintergrund: sofort neu laden.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 250));
    expect(_dashboardCalls(requests), 3);
  });
}
