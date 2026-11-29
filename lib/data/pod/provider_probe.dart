// Whether a pod provider can be reached right now.

import 'package:http/http.dart' as http;

/// True when [server] answers a request for its sign-in details within
/// [timeout], whatever the answer.
Future<bool> providerReachable(
  Uri server, {
  http.Client? client,
  Duration timeout = const Duration(seconds: 8),
}) async {
  final own = client == null ? http.Client() : null;
  try {
    await (client ?? own!)
        .get(server.resolve('/.well-known/openid-configuration'))
        .timeout(timeout);
    return true;
  } on Object {
    // No route, no name, no answer in time: all the same to the caller.
    return false;
  } finally {
    own?.close();
  }
}
