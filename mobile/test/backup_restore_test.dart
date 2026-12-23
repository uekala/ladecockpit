// Sicherung in der Handy-App einspielen (0.63.0): Datei wählen, Rückfrage, POST /api/restore.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ladecockpit_mobile/main.dart';
import 'package:ladecockpit_mobile/theme/app_theme.dart';
import 'package:ladecockpit_mobile/update_check.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart' show XFile;

final _zip = Uint8List.fromList([0x50, 0x4b, 3, 4, 0, 255]);
const _done = '{"ok":true,"sessions":42,"invoices":7}';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

void main() {
  group('client', () {
    late http.Request sent;
    CockpitClient client(int status, String body) => CockpitClient(
          httpClient: MockClient((request) async {
            sent = request;
            return http.Response(body, status);
          }),
          serverUrlProvider: () async => 'https://cockpit.example/',
          passwordProvider: () async => 'secret',
        );

    test('sends the file unchanged as application/zip', () async {
      final result = await client(200, _done).restoreBackup(_zip);
      expect(result['sessions'], 42);
      expect(sent.method, 'POST');
      expect(sent.url.path, '/api/restore');
      expect(sent.headers['content-type'], 'application/zip');
      expect(sent.headers['authorization'], isNotEmpty);
      expect(sent.bodyBytes, _zip);
    });

    for (final (status, detail, text) in [
      (400, 'This ZIP file is not a Ladecockpit backup.', 'keine lesbare Ladecockpit-Sicherung'),
      (400, 'This backup was made by a newer Ladecockpit. Update first, then restore.', 'neueren Ladecockpit'),
      (401, 'x', 'App-Passwort'),
      (404, 'x', 'aktualisieren'),
      (413, 'x', 'zu groß'),
      (500, 'x', 'HTTP 500'),
    ]) {
      test('HTTP $status is explained: $text', () {
        expect(client(status, jsonEncode({'detail': detail})).restoreBackup(_zip),
            throwsA(isA<CockpitException>().having((e) => e.message, 'text', contains(text))));
      });
    }
  });

  group('app', () {
    late List<http.Request> restores;
    late int loads;

    Future<void> open(WidgetTester tester,
        {XFile? file, String mode = 'live', Future<http.Response> Function()? answer}) async {
      restores = [];
      loads = 0;
      final data = jsonDecode(File('test/fixtures/dashboard_demo.json').readAsStringSync())
          as Map<String, dynamic>;
      data['mode'] = mode;
      tester.view.physicalSize = const Size(1080, 30000);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.dark,
        home: DashboardPage(
          updates: UpdateChecker(isAndroid: false),
          pickBackup: () async => file,
          client: CockpitClient(
            httpClient: MockClient((request) async {
              if (request.url.path == '/api/restore') {
                restores.add(request);
                return answer == null ? http.Response(_done, 200) : await answer();
              }
              loads++;
              return http.Response(jsonEncode(data), 200,
                  headers: {'content-type': 'application/json; charset=utf-8'});
            }),
            serverUrlProvider: () async => 'http://192.168.1.20:8077',
            passwordProvider: () async => 'secret',
          ),
        ),
      ));
      await _settle(tester);
      await tester.tap(find.widgetWithText(NavigationDestination, 'Auswertung').first);
      await _settle(tester);
    }

    final tile = find.byKey(const ValueKey('backup-restore'));
    final confirm = find.byKey(const ValueKey('backup-restore-confirm'));
    XFile backup() => XFile.fromData(_zip, path: '/tmp/ladecockpit-sicherung-2026-12-20.zip');

    testWidgets('restores only after the question, then reloads', (tester) async {
      final answer = Completer<http.Response>();
      await open(tester, file: backup(), answer: () => answer.future);
      await tester.tap(tile);
      await _settle(tester);
      expect(find.text('ladecockpit-sicherung-2026-12-20.zip'), findsOneWidget);
      expect(restores, isEmpty);

      await tester.tap(confirm);
      await _settle(tester);
      expect(restores.single.bodyBytes, _zip);
      expect(find.text('Wird eingespielt …'), findsOneWidget);
      await tester.tap(tile);                        // kein zweites Mal, solange es läuft
      await _settle(tester);
      expect(confirm, findsNothing);

      final before = loads;
      answer.complete(http.Response(_done, 200));
      await _settle(tester);
      expect(find.text('Sicherung eingespielt: 42 Ladungen, 7 Rechnungen.'), findsOneWidget);
      expect(find.text('Wird eingespielt …'), findsNothing);
      expect(loads, greaterThan(before));
    });

    testWidgets('cancelling the question or the file picker sends nothing', (tester) async {
      await open(tester, file: backup());
      await tester.tap(tile);
      await _settle(tester);
      await tester.tap(find.text('Abbrechen'));
      await _settle(tester);
      expect(confirm, findsNothing);
      expect(restores, isEmpty);

      await tester.pumpWidget(const SizedBox());
      await open(tester);
      await tester.tap(tile);
      await _settle(tester);
      expect(confirm, findsNothing);
      expect(restores, isEmpty);
    });

    testWidgets('a refused file is explained and can be tried again', (tester) async {
      await open(tester, file: backup(),
          answer: () async => http.Response('{"detail":"This is not a ZIP file."}', 400));
      await tester.tap(tile);
      await _settle(tester);
      await tester.tap(confirm);
      await _settle(tester);
      expect(find.textContaining('Es wurde nichts geändert.'), findsOneWidget);
      expect(tester.widget<ListTile>(tile).onTap, isNotNull);
    });

    testWidgets('the demo has nothing to restore', (tester) async {
      await open(tester, file: backup(), mode: 'demo');
      expect(tile, findsNothing);
    });
  });
}
