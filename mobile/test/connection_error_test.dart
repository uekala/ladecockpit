import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ladecockpit_mobile/main.dart';

void main() {
  group('connectionErrorMessage', () {
    test('explains request timeouts', () {
      expect(
        connectionErrorMessage(TimeoutException('timed out')),
        contains('Zeitüberschreitung'),
      );
    });

    test('explains unreachable servers and VPN connectivity', () {
      final message = connectionErrorMessage(const SocketException('no route'));
      expect(message, contains('Server nicht erreichbar'));
      expect(message, contains('VPN/Tailscale'));
      expect(message, contains('no route'));
    });

    test('explains HTTPS handshake failures', () {
      final message = connectionErrorMessage(
        const HandshakeException('bad certificate'),
      );
      expect(message, contains('HTTPS-Zertifikat'));
    });

    test('explains HTTP transport failures', () {
      expect(
        connectionErrorMessage(const HttpException('connection reset')),
        contains('connection reset'),
      );
    });

    test('explains invalid server responses', () {
      expect(
        connectionErrorMessage(const FormatException('invalid json')),
        contains('ungültige Antwort'),
      );
    });

    test('puts the diagnosis of unknown errors on its own line', () {
      final message = connectionErrorMessage(StateError('kaputt'));
      expect(message, startsWith('Verbindung fehlgeschlagen.\nDiagnose: StateError'));
      expect(message, contains('kaputt'));
      expect(message, isNot(contains(r'\n')));
    });

    test('keeps actionable authentication messages', () {
      const error = CockpitException('Anmeldung fehlgeschlagen. Passwort prüfen.');
      expect(connectionErrorMessage(error), error.message);
    });
  });

  group('connectionHint', () {
    NetworkSnapshot net(List<(String, List<String>)> interfaces) =>
        NetworkSnapshot.fromInterfaces(interfaces.map(
            (i) => (i.$1, i.$2.map((a) => InternetAddress(a)).toList())));

    final mobileOnly = net([('rmnet_data0', ['10.120.3.4'])]);
    final mobileWithTailscale = net([('rmnet_data0', ['10.120.3.4']), ('tun0', ['100.90.1.2'])]);
    final homeWifi = net([('wlan0', ['192.168.1.20'])]);

    test('reads Wi-Fi, mobile data and VPN from interface names', () {
      expect(mobileOnly.mobileData, isTrue);
      expect(mobileOnly.wifi, isFalse);
      expect(mobileOnly.vpn, isFalse);
      expect(mobileWithTailscale.vpn, isTrue);
      expect(homeWifi.wifi, isTrue);
      // iOS: utun-Schnittstellen mit nur IPv6 gehören dem System, nicht einem VPN.
      final ios = net([('pdp_ip0', ['10.1.2.3']), ('utun0', ['fd00::1'])]);
      expect(ios.mobileData, isTrue);
      expect(ios.vpn, isFalse);
    });

    test('classifies the server address', () {
      expect(serverNetworkOf('100.78.111.102'), ServerNetwork.tailscale);
      expect(serverNetworkOf('ha.tail1234.ts.net'), ServerNetwork.tailscale);
      expect(serverNetworkOf('[fd7a:115c:a1e0::1]'), ServerNetwork.tailscale);
      expect(serverNetworkOf('192.168.178.30'), ServerNetwork.home);
      expect(serverNetworkOf('homeassistant.local'), ServerNetwork.home);
      expect(serverNetworkOf('cockpit.example.com'), ServerNetwork.other);
    });

    test('home address on mobile data points to the Tailscale address', () {
      final hint = connectionHint('http://192.168.178.30:8077', mobileOnly);
      expect(hint, contains('mobile Daten'));
      expect(hint, contains('192.168.178.30'));
      expect(hint, contains('beginnt mit 100.'));
      // Auch mit Tailscale an: die Heimnetz-Adresse erreicht es nicht.
      expect(connectionHint('http://192.168.178.30:8077', mobileWithTailscale), hint);
    });

    test('Tailscale address with Tailscale off asks to turn it on', () {
      expect(connectionHint('http://100.78.111.102:8077', mobileOnly), contains('Tailscale ist auf dem Handy offenbar aus'));
      expect(connectionHint('http://100.78.111.102:8077', mobileWithTailscale), isNull);
    });

    test('no hint at home in Wi-Fi or for public addresses', () {
      expect(connectionHint('http://192.168.178.30:8077', homeWifi), isNull);
      expect(connectionHint('https://cockpit.example.com', mobileOnly), isNull);
      expect(connectionHint(null, mobileOnly), isNull);
    });

    test('without network details a home address still gets a cautious hint', () {
      expect(connectionHint('http://192.168.178.30:8077', null), startsWith('Bist du unterwegs?'));
      expect(connectionHint('http://100.78.111.102:8077', null), isNull);
    });

    test('the hint is added to timeouts and unreachable servers only', () {
      const hint = 'Tailscale einschalten.';
      expect(connectionErrorMessage(TimeoutException('t'), hint: hint), endsWith('\n\n$hint'));
      expect(connectionErrorMessage(const SocketException('no route'), hint: hint), endsWith('\n\n$hint'));
      expect(connectionErrorMessage(const FormatException('x'), hint: hint), isNot(contains(hint)));
    });
  });
}
