// Homescreen-Widget (Android): Nach jedem Laden des Cockpits schreibt die App die wichtigsten Werte
// in den Speicher des Widgets (Kanal ladecockpit/widget, siehe tool/add-android-widget.py).
// Das Widget zeigt den Stand, den die App zuletzt geladen hat; ein Tipp darauf öffnet die App.
import 'dart:io';

import 'package:flutter/services.dart';

import 'format.dart';
import 'l10n.dart';

class HomeWidgetBridge {
  static const channel = MethodChannel('ladecockpit/widget');

  /// Texte für das Widget aus der Antwort von /api/dashboard.
  static Map<String, String> values(Map<String, dynamic> data, DateTime now) {
    Map<String, dynamic>? map(dynamic v) => v is Map<String, dynamic> ? v : null;
    final status = map(data['status']) ?? {};
    final month = map(data['month']) ?? {};
    final forecast = map(data['forecast']) ?? {};
    final soc = status['soc'];
    final power = status['power'];
    final target = status['target'];
    final charging = status['charging'] == true;
    final cost = month['total_cost'] ?? month['cost'];
    final sessions = month['sessions'];
    String two(int v) => v.toString().padLeft(2, '0');
    return {
      'soc': soc is num ? '${formatNumber(soc, 0)} %' : '–',
      'status': charging
          ? (power is num ? trf('Lädt · {0} kW', [formatNumber(power, 0)]) : tr('Wird geladen'))
          : target is num ? trf('Ladelimit {0} %', [formatNumber(target, 0)]) : tr('Ladecockpit'),
      'month': cost is num
          ? trf('{0} € diesen Monat', [formatNumber(cost, 2)]) +
              (sessions is num ? ' · ${trf('{0} Ladungen', [formatNumber(sessions, 0)])}' : '')
          : '',
      'next': forecast['date_label'] is String ? trf('Laden bis {0}', [forecast['date_label']]) : '',
      'updated': trf('Stand {0}', ['${two(now.hour)}:${two(now.minute)}']),
    };
  }

  /// Nur auf Android; anderswo (iOS, Tests) passiert nichts.
  static Future<void> update(Map<String, dynamic> data, DateTime now) async {
    if (!Platform.isAndroid) return;
    try {
      await channel.invokeMethod<bool>('update', values(data, now));
    } catch (_) {
      // Ein Build ohne Widget kennt den Kanal nicht – das Cockpit läuft trotzdem.
    }
  }
}
