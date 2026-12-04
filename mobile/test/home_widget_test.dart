import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ladecockpit_mobile/home_widget_bridge.dart';
import 'package:ladecockpit_mobile/l10n.dart';

void main() {
  final data = jsonDecode(File('test/fixtures/dashboard_demo.json').readAsStringSync()) as Map<String, dynamic>;
  final now = DateTime(2026, 12, 4, 7, 5);

  test('the widget shows battery, charging, month and the next stop', () {
    appLanguage = 'de';
    expect(HomeWidgetBridge.values(data, now), {
      'soc': '35 %',
      'status': 'Lädt · 104 kW',
      'month': '82,02 € diesen Monat · 5 Ladungen',
      'next': 'Laden bis Di., 17.11.',
      'updated': 'Stand 07:05',
    });
  });

  test('parked, in English, without month figures', () {
    appLanguage = 'en';
    final parked = {
      ...data,
      'status': {...data['status'] as Map<String, dynamic>, 'charging': false},
      'month': <String, dynamic>{},
      'forecast': <String, dynamic>{},
    };
    final values = HomeWidgetBridge.values(parked, now);
    expect(values['status'], 'Charge limit 80 %');
    expect(values['month'], '');
    expect(values['next'], '');
    appLanguage = 'de';
  });

  test('outside Android nothing is sent', () async {
    await HomeWidgetBridge.update(data, now);      // läuft auf dem Testrechner ohne Kanal durch
  });
}
