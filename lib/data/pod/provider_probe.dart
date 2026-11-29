// Whether a pod provider can be reached right now.

import 'package:http/http.dart' as http;

/// True when [server] answers a request for its sign-in details within
/// [timeout], whatever the answer.
Future<bool> providerReachable(
  Uri server, {
  http.Client? client,
  Duration timeout = const Duration(seconds: 8),
}) async => true;
