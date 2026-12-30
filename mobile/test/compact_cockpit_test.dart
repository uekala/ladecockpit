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

  testWidgets('battery chart range filters only the weekly history', (tester) async {
    await _open(tester);
    await tester.tap(find.text('Statistiken'));
    await _settle(tester);

    expect(find.text('6 Messpunkte · geschätzte Reichweite im Wochenverlauf'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('battery-range-30')));
    await tester.tap(find.byKey(const ValueKey('battery-range-30')));
    await tester.pumpAndSettle();
    expect(find.text('5 Messpunkte · geschätzte Reichweite im Wochenverlauf'), findsOneWidget);
    expect(find.byKey(const ValueKey('battery-health-trend-30')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('battery-range-90')));
    await tester.tap(find.byKey(const ValueKey('battery-range-90')));
    await tester.pumpAndSettle();
    expect(find.text('6 Messpunkte · geschätzte Reichweite im Wochenverlauf'), findsOneWidget);
  });

  testWidgets('statistics tab renders all optional web statistics', (tester) async {
    await _open(tester, (data) {
      data['seasons'] = {
        'current': 'winter',
        'seasons': [
          {'id': 'winter', 'distance': 450, 'kwh_per_100': 19.2, 'per_100': 6.1},
          {'id': 'summer', 'distance': 800, 'kwh_per_100': 15.3, 'per_100': 4.9},
        ],
        'quarters': [],
      };
      data['standby'] = {'pct_day': 0.8, 'kwh_day': 0.6, 'cost_month': 4.86};
      data['records'] = {
        'cheapest': {'value': 0.2184, 'date': '2026-11-01T10:00:00Z'},
        'most_km_month': {'value': 2240, 'month': '2026-11'},
        'cheapest_month': {'value': 7.254, 'month': '2026-10'},
      };
      data['driving'] = {
        'days': 120,
        'distance': 3000,
        'per_day': 25,
        'per_driving_day': 55,
        'driving_days_share': 0.45,
        'trips': 230,
        'trips_per_week': 4.5,
        'trip_avg': 13.5,
        'trip_median': 12,
        'longest_trip': {'km': 210, 'date': '2026-11-01T12:00:00Z'},
        'by_weekday': [{'day': 0, 'km': 25, 'share': 0.1}],
        'by_slot': [{'id': 'morning', 'share': 0.4, 'km': 120}],
        'buckets': [{'id': 'short', 'trips': 2, 'km': 12, 'share_km': 0.3}],
      };
      data['slots'] = [{'id': 'morning', 'label': 'Morgens', 'range': '06–10'}];
    });
    await tester.tap(find.text('Statistiken'));
    await _settle(tester);
    expect(find.text('Winter gegen Sommer'), findsOneWidget);
    expect(find.text('Akku-Verlust im Stand'), findsOneWidget);
    expect(find.text('Bestwerte & Rekorde'), findsOneWidget);
    expect(find.text('0,218 €/kWh'), findsOneWidget);
    expect(find.text('7,25 €/100 km'), findsOneWidget);
    expect(find.text('November 2026'), findsOneWidget);
    expect(find.text('Oktober 2026'), findsOneWidget);
    expect(find.text('So fährst du'), findsOneWidget);
    expect(find.text('Gesamtstrecke'), findsOneWidget);
    expect(find.text('Strecke pro Fahrtag'), findsOneWidget);
    expect(find.text('Fahrten insgesamt'), findsOneWidget);
    expect(find.text('Durchschnittliche Fahrt'), findsOneWidget);
    expect(find.text('12 km · 30 % der Strecke'), findsOneWidget);
    expect(find.byKey(const ValueKey('temperature-consumption-chart')), findsOneWidget);
    expect(find.byKey(const ValueKey('season-consumption-chart')), findsOneWidget);
    expect(find.byKey(const ValueKey('driving-weekday-chart')), findsOneWidget);
    expect(find.byKey(const ValueKey('driving-trip-length-chart')), findsOneWidget);
  });

  testWidgets('a slow sideways drag does not change the tab', (tester) async {
    await _open(tester);
    await tester.drag(find.byKey(const ValueKey('tab-swipe')), const Offset(-120, 0));
    await _settle(tester);
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, 0);
  });
}
