import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ladecockpit_mobile/app_lock.dart';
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
  tearDown(() => AppTheme.look.value = lookDynamic);

  testWidgets('the phone follows the server design and can switch to the classic one', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final data = jsonDecode(File('test/fixtures/dashboard_demo.json').readAsStringSync())
        as Map<String, dynamic>;
    var serverLook = 'dynamic';
    final saved = <String>[];
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = CockpitClient(
      httpClient: MockClient((request) async {
        if (request.method == 'PUT' && request.url.path == '/api/look') {
          serverLook = (jsonDecode(request.body) as Map)['look'] as String;
          saved.add(serverLook);
          return http.Response(jsonEncode({'look': serverLook}), 200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }
        return http.Response(jsonEncode({...data, 'look': serverLook}), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }),
      serverUrlProvider: () async => 'http://192.168.1.20:8077',
      passwordProvider: () async => 'secret',
    );
    AppTheme.look.value = lookClassic;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.dark,
      home: DashboardPage(
        client: client,
        updates: UpdateChecker(isAndroid: false),
        lock: AppLock(deviceSupported: () async => false, authenticate: (_) async => false),
      ),
    ));
    await _settle(tester);
    expect(AppTheme.look.value, lookDynamic);

    await tester.tap(find.byTooltip('Verbindung').first);
    await _settle(tester);
    expect(find.byKey(const ValueKey('look-pick')), findsOneWidget);
    await tester.ensureVisible(find.text('Klassisch'));
    await tester.tap(find.text('Klassisch'));
    await _settle(tester);
    await tester.tap(find.text('Speichern & verbinden'));
    await _settle(tester);

    expect(saved, ['classic']);
    expect(AppTheme.look.value, lookClassic);
  });
}
