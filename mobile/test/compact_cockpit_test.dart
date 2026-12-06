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

/// Öffnet das Cockpit mit den Demodaten auf einem gewöhnlichen Handy (393 × 873 dp).
Future<Map<String, dynamic>> _open(WidgetTester tester, [void Function(Map<String, dynamic>)? change]) async {
  final data = jsonDecode(File('test/fixtures/dashboard_demo.json').readAsStringSync())
      as Map<String, dynamic>;
  change?.call(data);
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
  return data;
}

void main() {
  testWidgets('the month sits in the car block, on the first screen', (tester) async {
    await _open(tester);
    final month = find.byKey(const ValueKey('hero-month'));
    expect(month, findsOneWidget);
    expect(find.descendant(of: month, matching: find.text('82,02 €')), findsOneWidget);
    expect(find.descendant(of: month, matching: find.text('5')), findsOneWidget);
    expect(find.descendant(of: month, matching: find.text('0,47 €/kWh')), findsOneWidget);
    // Unterkante des Monats über der Navigationsleiste: ohne Scrollen zu sehen.
    expect(tester.getBottomLeft(month).dy, lessThan(873 - 72));
  });

  testWidgets('without month figures the line is left out', (tester) async {
    await _open(tester, (data) => data['month'] = <String, dynamic>{});
    expect(find.byKey(const ValueKey('hero-month')), findsNothing);
  });

  testWidgets('swiping left and right changes the tab', (tester) async {
    await _open(tester);
    NavigationBar bar() => tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(bar().selectedIndex, 0);
    await tester.fling(find.byKey(const ValueKey('tab-swipe')), const Offset(-300, 0), 1200);
    await _settle(tester);
    expect(bar().selectedIndex, 1);
    await tester.fling(find.byKey(const ValueKey('tab-swipe')), const Offset(-300, 0), 1200);
    await _settle(tester);
    expect(bar().selectedIndex, 2);
    await tester.fling(find.byKey(const ValueKey('tab-swipe')), const Offset(-300, 0), 1200);
    await _settle(tester);
    expect(bar().selectedIndex, 3);
    await tester.fling(find.byKey(const ValueKey('tab-swipe')), const Offset(-300, 0), 1200);
    await _settle(tester);
    expect(bar().selectedIndex, 3);
    await tester.fling(find.byKey(const ValueKey('tab-swipe')), const Offset(300, 0), 1200);
    await _settle(tester);
    expect(bar().selectedIndex, 2);
  });

  testWidgets('statistics tab shows web statistics on mobile', (tester) async {
    await _open(tester);
    await tester.tap(find.text('Statistiken'));
    await _settle(tester);
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, 3);
    expect(find.text('Akku-Gesundheit'), findsOneWidget);
    expect(find.text('Verbrauch je Außentemperatur'), findsOneWidget);
  });

  testWidgets('a slow sideways drag does not change the tab', (tester) async {
    await _open(tester);
    await tester.drag(find.byKey(const ValueKey('tab-swipe')), const Offset(-120, 0));
    await _settle(tester);
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, 0);
  });
}
