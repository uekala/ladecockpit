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

Future<void> _openCockpit(WidgetTester tester, void Function(Map<String, dynamic> data) change) async {
  final data = jsonDecode(File('test/fixtures/dashboard_demo.json').readAsStringSync())
      as Map<String, dynamic>;
  change(data);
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
}

void main() {
  testWidgets('the cockpit shows the route, the amps and the charge limit from the car', (tester) async {
    await _openCockpit(tester, (data) {
      final status = data['status'] as Map<String, dynamic>;
      status['charging'] = true;
      status['target'] = 90;
      status['target_source'] = 'car';
      data['vehicle'] = {
        'charge_limit': 90,
        'route': {'destination': 'Hamburg', 'arrival_soc': 23, 'minutes': 42},
        'charging': {'current_request': 16, 'current': 16, 'phases': 3},
      };
    });
    expect(find.text('Ladelimit 90 % (Auto)'), findsOneWidget);
    expect(find.text('Unterwegs nach Hamburg · Ankunft mit 23 % · in 42 min'), findsOneWidget);
    expect(find.text('16 A · 3 Phasen'), findsOneWidget);
  });

  testWidgets('the cockpit says when the car is preconditioning', (tester) async {
    await _openCockpit(tester, (data) {
      data['vehicle'] = {
        'conditioning': {'battery': true, 'cabin': true, 'precondition': true, 'inside_temp': 14.8, 'target_temp': 21},
      };
    });
    expect(find.text('Akku und Innenraum werden vorkonditioniert · innen 15 → 21 °C'), findsOneWidget);
  });

  testWidgets('without values from the car the cockpit stays as before', (tester) async {
    await _openCockpit(tester, (data) => data.remove('vehicle'));
    expect(find.byKey(const ValueKey('car-route')), findsNothing);
    expect(find.byKey(const ValueKey('charge-amps')), findsNothing);
    expect(find.byKey(const ValueKey('car-conditioning')), findsNothing);
  });
}
