import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ladecockpit_mobile/main.dart';
import 'package:ladecockpit_mobile/theme/app_theme.dart';
import 'package:ladecockpit_mobile/update_check.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('long-term totals are not duplicated in the live cockpit', (tester) async {
    final data = jsonDecode(File('test/fixtures/dashboard_demo.json').readAsStringSync())
        as Map<String, dynamic>;
    tester.view.physicalSize = const Size(1080, 24000);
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
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(find.text('Gesamt'), findsNothing);
    expect(find.text('Gefahrene Strecke'), findsNothing);
  });
}
