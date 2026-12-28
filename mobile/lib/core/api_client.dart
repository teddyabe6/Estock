import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../l10n/strings.dart';
import 'bank_messages.dart';
import 'version.dart';

/// Errors the API returns, in the shape the backend uses.
class ApiException implements Exception {
  ApiException(this.statusCode, this.code, this.message, [this.details]);

  final int statusCode;
  final String code;
  final String message;
  final Object? details;

  /// The caller needs to sign in again.
  bool get isAuthError => statusCode == 401;

  /// The request never reached the server, so it is safe to retry later.
  bool get isNetworkError => statusCode == 0;

  /// This version of the app may no longer be used: the platform wants it
  /// updated first.  Nothing about the request itself was wrong, so work
  /// waiting to be sent keeps waiting for the new version to send it.
  bool get isUpdateRequired => code == 'app_update_required';

  /// The server, or something in front of it, could not answer just now: it
  /// is busy, restarting, or asking us to slow down.  Nothing about the
  /// request was wrong, so sending the same thing again later is right.
  bool get isTemporary =>
      statusCode == 408 ||
      statusCode == 429 ||
      statusCode == 502 ||
      statusCode == 503 ||
      statusCode == 504;

  /// The server itself broke while handling this.  Often the next try works;
  /// if it keeps breaking on the same request, a person has to look.
  bool get isServerError => statusCode >= 500 && !isTemporary;

  /// The server refused the request on its merits; retrying will not help.
  bool get isPermanent =>
      statusCode >= 400 &&
      statusCode < 500 &&
      !isAuthError &&
      !isUpdateRequired &&
      !isTemporary;

  @override
  String toString() => message;
}

/// Thin HTTP client for the Suqe API.
///
/// It carries the session token and turns failures into [ApiException];
/// every business rule stays on the server.
class ApiClient {
  ApiClient({required this.baseUrl, http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  /// Where the server is.  Fixed by the build, or — in a copy built without
  /// one — whatever the person signing in said (see [AppState.useServer]).
  String baseUrl;
  final http.Client _http;

  /// Session token, set after sign-in and cleared on sign-out.
  String? token;

  /// Told when the server says this version of the app must be updated, with
  /// the server's own words, so the whole app can stop and say so.
  void Function(String message)? onUpdateRequired;

  /// Who is asking: every request says which version of the app sent it, and
  /// the owner's app that it is that one, so an update leads to it again.
  static Map<String, String> get _version => {
        'X-App-Version': appVersion,
        if (BankMessages.isHere) 'X-App-Edition': 'owner',
      };

  static const _timeout = Duration(seconds: 20);

  /// A picture on a slow connection takes longer than a sale.
  static const _uploadTimeout = Duration(seconds: 60);

  /// The language the app is in, so the server answers in it too: a refusal
  /// or a notice from the server reads in Amharic on a phone set to Amharic.
  static String get _language => currentLanguage.locale.languageCode;

  /// A query value may be a string or a list of them; a list becomes one
  /// parameter per entry, which is what the API reads as a list.
  Future<dynamic> get(String path, {Map<String, dynamic>? query, bool anonymous = false}) =>
      _send('GET', path, query: query, anonymous: anonymous);

  Future<dynamic> post(String path, {Object? body, bool anonymous = false}) =>
      _send('POST', path, body: body, anonymous: anonymous);

  Future<dynamic> patch(String path, {Object? body}) => _send('PATCH', path, body: body);

  Future<dynamic> put(String path, {Object? body}) => _send('PUT', path, body: body);

  Future<dynamic> delete(String path) => _send('DELETE', path);

  /// A file the server will only hand to somebody signed in — a payment
  /// slip, say, which is a stranger's banking document and has no public
  /// link on purpose.  Returns its bytes and what kind of thing they are.
  Future<(Uint8List, String)> getBytes(String path) async {
    final headers = <String, String>{..._version, 'Accept-Language': _language};
    if (token != null) headers['Authorization'] = 'Bearer $token';
    late http.Response response;
    try {
      response = await _http
          .get(Uri.parse('$baseUrl$path'), headers: headers)
          .timeout(_timeout);
    } on TimeoutException {
      throw ApiException(0, 'timeout', tr('The server took too long to answer.'));
    } catch (_) {
      throw ApiException(0, 'network_error', tr('No connection.'));
    }
    if (response.statusCode >= 400) {
      final dynamic payload = _tryDecode(utf8.decode(response.bodyBytes));
      final map =
          payload is Map<String, dynamic> ? payload : const <String, dynamic>{};
      throw _failed(ApiException(
        response.statusCode,
        map['code'] as String? ?? 'error',
        map['message'] as String? ?? tr('Request failed ({status})', {'status': response.statusCode}),
        map['details'],
      ));
    }
    return (
      response.bodyBytes,
      response.headers['content-type'] ?? 'application/octet-stream',
    );
  }

  Future<dynamic> _send(
    String method,
    String path, {
    Object? body,
    Map<String, dynamic>? query,
    bool anonymous = false,
  }) async {
    final uri = Uri.parse('$baseUrl$path').replace(
      queryParameters: query?.isEmpty ?? true ? null : query,
    );

    final headers = <String, String>{
      ..._version,
      'Accept': 'application/json',
      'Accept-Language': _language,
    };
    if (body != null) headers['Content-Type'] = 'application/json';
    if (!anonymous && token != null) headers['Authorization'] = 'Bearer $token';

    late http.Response response;
    try {
      final request = http.Request(method, uri)..headers.addAll(headers);
      if (body != null) request.body = jsonEncode(body);
      final streamed = await _http.send(request).timeout(_timeout);
      response = await http.Response.fromStream(streamed);
    } on TimeoutException {
      throw ApiException(0, 'timeout', tr('The server took too long to answer.'));
    } catch (_) {
      // Anything that stops the request reaching the server is a network
      // problem: the operation can be queued and retried (see Outbox).
      throw ApiException(
        0,
        'network_error',
        tr('No connection. Your work is saved and will sync when you are back online.'),
      );
    }

    return _answer(response);
  }

  /// Send one file as a form's `file` field — a shop's logo, say — with
  /// any [fields] beside it, such as the plan a slip pays for.  The server
  /// works out what kind of file it is from the file itself.
  Future<dynamic> upload(
    String path, {
    required List<int> bytes,
    required String filename,
    Map<String, String> fields = const {},
  }) async {
    final request = http.MultipartRequest('POST', Uri.parse('$baseUrl$path'))
      ..headers.addAll({
        ..._version,
        'Accept': 'application/json',
        'Accept-Language': _language,
        if (token != null) 'Authorization': 'Bearer $token',
      })
      ..fields.addAll(fields)
      ..files.add(http.MultipartFile.fromBytes('file', bytes, filename: filename));

    late http.Response response;
    try {
      final streamed = await _http.send(request).timeout(_uploadTimeout);
      response = await http.Response.fromStream(streamed);
    } on TimeoutException {
      throw ApiException(0, 'timeout', tr('The server took too long to answer.'));
    } catch (_) {
      throw ApiException(0, 'network_error', tr('This needs a connection'));
    }
    return _answer(response);
  }

  /// What the server answered: its JSON, or the refusal as an [ApiException].
  dynamic _answer(http.Response response) {
    if (response.statusCode == 204) return null;

    final status = response.statusCode;
    final text = utf8.decode(response.bodyBytes, allowMalformed: true);
    final dynamic payload = text.isEmpty ? null : _tryDecode(text);

    // Something between this phone and the server can answer in its place:
    // the mobile network's "top up your balance" page, a wifi sign-in page,
    // a redirect to either.  Those arrive as 200 or 30x.  The server itself
    // only ever answers a call like this in JSON, so anything else is the
    // same as no connection: nothing reached the server, and the work must
    // stay queued rather than be taken for done.
    final notJson = text.trim().isNotEmpty && payload == null && text.trim() != 'null';
    if ((status >= 300 && status < 400) || (status < 300 && notJson)) {
      throw ApiException(
        0,
        'not_the_server',
        tr('No connection. Your work is saved and will sync when you are back online.'),
      );
    }

    if (response.statusCode >= 400) {
      final map = payload is Map<String, dynamic> ? payload : const <String, dynamic>{};
      throw _failed(ApiException(
        response.statusCode,
        map['code'] as String? ?? 'error',
        map['message'] as String? ?? tr('Request failed ({status})', {'status': response.statusCode}),
        map['details'],
      ));
    }
    return payload;
  }

  /// Every refusal passes through here on its way to the caller.
  ApiException _failed(ApiException error) {
    if (error.isUpdateRequired) onUpdateRequired?.call(error.message);
    return error;
  }

  dynamic _tryDecode(String text) {
    try {
      return jsonDecode(text);
    } catch (_) {
      return null;
    }
  }

  void close() => _http.close();
}
