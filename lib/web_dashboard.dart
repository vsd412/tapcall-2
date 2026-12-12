import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'web_dashboard_page.dart';

String generateDashboardPin() =>
    Random.secure().nextInt(1000000).toString().padLeft(6, '0');

typedef DashboardReply = ({int status, Object body});

class DashboardApi {
  DashboardApi({
    required this.status,
    required this.contacts,
    required this.sos,
    required this.notice,
  });

  final Map<String, Object?> Function() status;
  final List<Map<String, Object?>> Function() contacts, sos;
  final bool Function(String sender, String message) notice;
  String _pin = generateDashboardPin();
  String get pin => _pin;
  int _failures = 0;
  DateTime _windowEnd = DateTime.fromMillisecondsSinceEpoch(0);

  void changePin(String value) {
    if (!RegExp(r'^[0-9]{6}$').hasMatch(value)) {
      throw ArgumentError('Enter six digits');
    }
    _pin = value;
    _failures = 0;
  }

  bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  int authorize(String? supplied) {
    final now = DateTime.now();
    if (!now.isBefore(_windowEnd)) {
      _windowEnd = now.add(const Duration(minutes: 1));
      _failures = 0;
    }
    if (_failures >= 10) return 429;
    if (supplied == null || !_constantTimeEquals(supplied, pin)) {
      _failures++;
      return 401;
    }
    _failures = 0;
    return 200;
  }

  DashboardReply handle(
    String method,
    String path,
    String? supplied, {
    String body = '',
  }) {
    final code = authorize(supplied);
    if (code != 200) return (status: code, body: {'error': 'Access denied'});
    switch ((method, path)) {
      case ('GET', '/api/status'):
        return (status: 200, body: status());
      case ('GET', '/api/contacts'):
        return (status: 200, body: contacts());
      case ('GET', '/api/sos'):
        return (status: 200, body: sos());
      case ('POST', '/api/notice'):
        try {
          final data = jsonDecode(body);
          if (data case {'sender': String sender, 'message': String text}) {
            sender = sender.trim();
            text = text.trim();
            if (sender.isNotEmpty &&
                sender.length <= 40 &&
                text.isNotEmpty &&
                text.length <= 400) {
              if (!notice(sender, text)) {
                return (
                  status: 409,
                  body: {'error': 'Previous notice still open'},
                );
              }
              return (status: 200, body: {'sent': true});
            }
          }
        } on FormatException {
          // Respond with the same validation error as malformed fields.
        }
        return (status: 400, body: {'error': 'Check sender and message'});
      default:
        return (status: 404, body: {'error': 'Unknown endpoint'});
    }
  }
}

class WebDashboard {
  WebDashboard(this.api);
  final DashboardApi api;
  HttpServer? _server;
  int _generation = 0;
  int? get port => _server?.port;

  String? get url =>
      _server == null ? null : 'http://${_server!.address.address}:$port';

  Future<void> start({
    InternetAddress? address,
    int port = 8765,
    bool wifiOnly = false,
  }) async {
    final generation = ++_generation;
    if (_server != null) return;
    if (wifiOnly) {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      );
      address = interfaces
          .where(
            (i) =>
                i.name.startsWith('wlan') ||
                i.name.startsWith('wifi') ||
                i.name == 'en0',
          )
          .expand((i) => i.addresses)
          .firstOrNull;
      if (generation != _generation) return;
      if (address == null) throw const SocketException('Wi-Fi unavailable');
    }
    final server = await HttpServer.bind(
      address ?? InternetAddress.anyIPv4,
      port,
    );
    if (generation != _generation) {
      await server.close(force: true);
      return;
    }
    _server = server;
    server.idleTimeout = const Duration(seconds: 15);
    server.listen((request) => _serve(server, request));
  }

  Future<void> stop() async {
    _generation++;
    final server = _server;
    _server = null;
    await server?.close(force: true);
  }

  Future<void> _serve(HttpServer server, HttpRequest request) async {
    final response = request.response;
    try {
      response.headers
        ..set('Cache-Control', 'no-store')
        ..set('X-Content-Type-Options', 'nosniff')
        ..set('Referrer-Policy', 'no-referrer')
        ..set(
          'Content-Security-Policy',
          "default-src 'none'; script-src 'self'; style-src 'unsafe-inline'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'",
        );
      final path = request.uri.path;
      if (request.method == 'GET' && (path == '/' || path == '/dashboard.js')) {
        response.headers.contentType = path == '/'
            ? ContentType.html
            : ContentType('application', 'javascript', charset: 'utf-8');
        response.write(path == '/' ? dashboardPage : dashboardScript);
        return;
      }
      final supplied = request.headers['x-tapcall-pin']?.singleOrNull;
      var body = '';
      if (request.method == 'POST' && path == '/api/notice') {
        final code = api.authorize(supplied);
        if (code != 200) {
          response.statusCode = code;
          return;
        }
        if (request.headers.contentType?.mimeType != 'application/json') {
          response.statusCode = 415;
          return;
        }
        final bytes = <int>[];
        final deadline = Stopwatch()..start();
        await for (final chunk in request.timeout(const Duration(seconds: 5))) {
          if (deadline.elapsed.inSeconds >= 10) {
            throw TimeoutException('notice');
          }
          if (bytes.length + chunk.length > 4096) {
            response.statusCode = 413;
            return;
          }
          bytes.addAll(chunk);
        }
        body = utf8.decode(bytes);
      }
      if (!identical(server, _server)) return;
      final reply = api.handle(request.method, path, supplied, body: body);
      response.statusCode = reply.status;
      response.headers.contentType = ContentType.json;
      response.write(jsonEncode(reply.body));
    } on FormatException {
      response.statusCode = 400;
    } on TimeoutException {
      response.statusCode = 408;
    } on IOException {
      // The browser disconnected or the caregiver disabled the listener.
    } catch (_) {
      response.statusCode = 500;
    } finally {
      try {
        await response.close();
      } on IOException {
        // A closed socket has no response recipient.
      }
    }
  }
}
