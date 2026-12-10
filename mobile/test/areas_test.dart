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
  testWidgets('sections can be hidden: costs take the analysis tab and the month overview with them', (tester) async {
    final data = jsonDecode(File('test/fixtures/dashboard_demo.json').readAsStringSync())
        as Map<String, dynamic>;
    data['areas'] = {'costs': true, 'auto': true, 'stats': true};
    final saved = <Map<String, dynamic>>[];
    tester.view.physicalSize = const Size(1080, 16000);  // hoch, damit die ganze Liste gebaut wird
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const json = {'content-type': 'application/json; charset=utf-8'};
    final client = CockpitClient(
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/areas' && request.method == 'PUT') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          saved.add(body);
          data['areas'] = body;
          return http.Response(jsonEncode(body), 200, headers: json);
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
    expect(find.widgetWithText(NavigationDestination, 'Auswertung'), findsOneWidget);
    expect(find.text('MONATSÜBERBLICK'), findsOneWidget);

    await tester.tap(find.widgetWithText(NavigationDestination, 'Auswertung'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('areas-edit')));
    await _settle(tester);
    expect(find.text('Bereiche der App'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('area-costs')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('area-stats')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('areas-save')));
    await _settle(tester);

    expect(saved, [
      {'costs': false, 'auto': true, 'stats': false},
    ]);
    // Der Tab Auswertung ist weg, die App steht wieder im Cockpit, ohne Monatsüberblick.
    expect(find.widgetWithText(NavigationDestination, 'Auswertung'), findsNothing);
    expect(find.widgetWithText(NavigationDestination, 'Statistiken'), findsOneWidget);
    expect(find.text('MONATSÜBERBLICK'), findsNothing);
    expect(find.text('Ladecockpit'), findsOneWidget);

    // Auto & Automatik auch aus: ohne Statistiken bleiben nur Cockpit und Ladevorgänge.
    data['areas'] = {'costs': false, 'auto': false, 'stats': false};
    await tester.tap(find.byTooltip('Aktualisieren'));
    await _settle(tester);
    expect(find.byType(NavigationDestination), findsNWidgets(2));
  });
}
