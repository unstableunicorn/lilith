import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lilith/data/pod/provider_probe.dart';

void main() {
  final server = Uri.parse('https://pods.example.org/');

  test('a provider that answers is reachable, asked for its sign-in '
      'details', () async {
    final asked = <Uri>[];
    final client = MockClient((request) async {
      asked.add(request.url);
      return http.Response('{}', 200);
    });
    expect(await providerReachable(server, client: client), isTrue);
    expect(asked, [
      Uri.parse('https://pods.example.org/.well-known/openid-configuration'),
    ]);
  });

  test('any answer counts, an error page too: the network is there', () async {
    final client = MockClient((_) async => http.Response('gone', 503));
    expect(await providerReachable(server, client: client), isTrue);
  });

  test('no network is not reachable', () async {
    final client = MockClient(
      (_) async => throw const SocketException('no route'),
    );
    expect(await providerReachable(server, client: client), isFalse);
  });

  test('a failed request of any kind is not reachable', () async {
    final client = MockClient(
      (_) async => throw http.ClientException('connection closed'),
    );
    expect(await providerReachable(server, client: client), isFalse);
  });

  test('no answer in time is not reachable', () async {
    final never = Completer<http.Response>();
    final client = MockClient((_) => never.future);
    expect(
      await providerReachable(
        server,
        client: client,
        timeout: const Duration(milliseconds: 20),
      ),
      isFalse,
    );
  });
}
