import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// A server that answers the [routes] it is given — keyed like
/// "POST /auth/login" — and cannot be reached for anything else.  It keeps
/// every request, to check what the app sent.
class FakeServer {
  FakeServer(this.routes);

  final Map<String, Object? Function(http.Request request)> routes;
  final sent = <http.Request>[];

  MockClient get client => MockClient((request) async {
        sent.add(request);
        final path = request.url.path.replaceFirst('/api/v1', '');
        final answer = routes['${request.method} $path'];
        if (answer == null) throw http.ClientException('offline');
        final reply = answer(request);
        if (reply is http.Response) return reply;
        return json(reply);
      });

  /// The last request to [path], and what it carried.
  http.Request last(String method, String path) => sent.lastWhere(
        (request) => request.method == method && request.url.path.endsWith(path),
      );

  Map<String, dynamic> bodyOf(String method, String path) =>
      jsonDecode(last(method, path).body) as Map<String, dynamic>;

  bool asked(String method, String path) => sent.any(
        (request) => request.method == method && request.url.path.endsWith(path),
      );
}

http.Response json(Object? body, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
