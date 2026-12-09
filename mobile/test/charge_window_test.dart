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
  testWidgets('the charge window is shown by season and can be changed in the app', (tester) async {
    final data = jsonDecode(File('test/fixtures/dashboard_demo.json').readAsStringSync())
        as Map<String, dynamic>;
    final status = data['status'] as Map<String, dynamic>;
    status['floor'] = 20;
    status['target'] = 80;
    status['target_source'] = 'setting';
    status['season'] = 'winter';
    status['season_target'] = 80;
    status['window'] = {
      'floor': 15, 'target': 75, 'floor_winter': 20, 'target_winter': 80, 'winter_months': '11-3',
      'to_car': false, 'car_available': true,
    };
    final saved = <Map<String, dynamic>>[];
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = CockpitClient(
      httpClient: MockClient((request) async {
        if (request.method == 'PUT' && request.url.path == '/api/charge-window') {
          saved.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response(jsonEncode({...saved.last, 'car': 'set', 'car_target': 80}), 200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }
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
    await _settle(tester);

    expect(find.text('Winter 20–80 %'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('charge-window-edit')));
    await _settle(tester);
    expect(find.text('Ladefenster'), findsOneWidget);
    expect(find.text('Im Winter ein anderes Fenster'), findsOneWidget);

    // Ein Wert außerhalb des Bereichs sperrt das Speichern.
    await tester.enterText(find.byKey(const ValueKey('window-floor-winter')), '70');
    await tester.pump();
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('window-save'))).onPressed, isNull);

    await tester.enterText(find.byKey(const ValueKey('window-floor-winter')), '25');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('window-to-car')));
    await tester.tap(find.byKey(const ValueKey('window-to-car')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('window-save')));
    await _settle(tester);
    expect(saved, [
      {'floor': 15, 'target': 75, 'floor_winter': 25, 'target_winter': 80, 'winter_months': '11-3', 'to_car': true},
    ]);
    expect(find.text('Gespeichert. Ladelimit im Auto auf 80 % gesetzt'), findsOneWidget);
  });

  testWidgets('the trip button sets 100 % and can end the trip', (tester) async {
    final data = jsonDecode(File('test/fixtures/dashboard_demo.json').readAsStringSync())
        as Map<String, dynamic>;
    final status = data['status'] as Map<String, dynamic>;
    status['trip_available'] = true;
    status['trip'] = null;
    final calls = <String>[];
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = CockpitClient(
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/trip') {
          calls.add(request.method);
          if (request.method == 'POST') {
            status['trip'] = {'active': true, 'target': 100, 'back': 80, 'phase': 'charging'};
            return http.Response(jsonEncode({'car': 'set', 'trip': status['trip']}), 200,
                headers: {'content-type': 'application/json; charset=utf-8'});
          }
          status['trip'] = null;
          return http.Response(jsonEncode({'car': 'set', 'back': 80, 'trip': null}), 200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }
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
    await _settle(tester);

    expect(find.text('Reise: auf 100 % laden'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('trip-start')));
    await tester.tap(find.byKey(const ValueKey('trip-start')));
    await _settle(tester);
    expect(calls, ['POST']);
    expect(find.text('Ladelimit im Auto auf 100 % gesetzt. Nach der Abfahrt wieder 80 %.'), findsOneWidget);
    expect(find.text('Reise: 100 %, nach der Abfahrt wieder 80 %'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('trip-stop')));
    await tester.tap(find.byKey(const ValueKey('trip-stop')));
    await _settle(tester);
    expect(calls, ['POST', 'DELETE']);
    expect(find.text('Reise: auf 100 % laden'), findsOneWidget);
  });
}
