// Neu bei Tesla anmelden aus der Handy-App (0.59.0): POST /auth/start, danach /auth/code.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ladecockpit_mobile/main.dart';

void main() {
  late List<http.Request> requests;

  CockpitClient client(int status, String body) {
    requests = [];
    return CockpitClient(
      httpClient: MockClient((request) async {
        requests.add(request);
        return http.Response.bytes(utf8.encode(body), status, headers: {'content-type': 'application/json'});
      }),
      serverUrlProvider: () async => 'https://cockpit.example/',
      passwordProvider: () async => 'secret',
    );
  }

  test('start returns the Tesla page and the redirect of the server', () async {
    final api = client(200, '{"url":"https://auth.tesla.com/oauth2/v3/authorize?state=x",'
        '"redirect_uri":"http://localhost:8077/auth/callback"}');
    final start = await api.startTeslaLogin();
    expect(start.url.host, 'auth.tesla.com');
    expect(start.redirectUri, 'http://localhost:8077/auth/callback');
    expect(requests.single.method, 'POST');
    expect(requests.single.url.path, '/auth/start');
    expect(requests.single.headers['authorization'], isNotEmpty);
  });

  test('an older server says to update', () async {
    final api = client(405, '{"detail":"Method Not Allowed"}');
    expect(api.startTeslaLogin(), throwsA(isA<CockpitException>()
        .having((e) => e.toString(), 'text', contains('aktualisieren'))));
  });

  test('finish sends the pasted address and shows the server message on failure', () async {
    final ok = client(200, '{"ok":true}');
    await ok.finishTeslaLogin('  http://localhost:8077/auth/callback?code=abc&state=x ');
    expect(requests.single.url.path, '/auth/code');
    expect(jsonDecode(requests.single.body), {'value': 'http://localhost:8077/auth/callback?code=abc&state=x'});

    final refused = client(400, '{"detail":"No code found."}');
    expect(refused.finishTeslaLogin('x'), throwsA(isA<CockpitException>()
        .having((e) => e.toString(), 'text', contains('No code found.'))));
  });

  test('only the redirect of this sign-in is taken from the clipboard', () {
    const address = 'http://localhost:8077/auth/callback?locale=de-DE&code=abc&state=S1&issuer=x';
    expect(looksLikeTeslaRedirect(address), isTrue);
    expect(looksLikeTeslaRedirect(address, state: 'S1'), isTrue);
    expect(looksLikeTeslaRedirect(address, state: 'OLD'), isFalse);
    expect(looksLikeTeslaRedirect('http://localhost:8077/auth/callback?error=denied'), isFalse);
    expect(looksLikeTeslaRedirect('Einkaufsliste: Milch'), isFalse);
  });
}
