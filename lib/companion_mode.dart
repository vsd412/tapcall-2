import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'preferences.dart';

enum AppRole { senior, caregiver }

AppRole appRole(SharedPreferences prefs) =>
    prefs.getString('appRole') == 'caregiver'
    ? AppRole.caregiver
    : AppRole.senior;

Future<void> setAppRole(AppRole role) => savePreference('appRole', role.name);

class SeniorConnection {
  const SeniorConnection(this.host, this.pin, this.demo);
  final String host, pin;
  final bool demo;

  factory SeniorConnection.read(SharedPreferences prefs) {
    final host = prefs.getString('seniorHost') ?? '';
    return SeniorConnection(
      host,
      prefs.getString('seniorPin') ?? '',
      prefs.getBool('demoMode') ?? host.isEmpty,
    );
  }

  bool get validHost {
    final uri = Uri.tryParse(host);
    return uri != null &&
        {'http', 'https'}.contains(uri.scheme) &&
        uri.host.isNotEmpty &&
        uri.port > 0 &&
        uri.port <= 65535 &&
        uri.userInfo.isEmpty &&
        !uri.hasQuery &&
        !uri.hasFragment &&
        (uri.path.isEmpty || uri.path == '/');
  }

  Future<void> save(SharedPreferences prefs) async {
    if (!await prefs.setString('seniorHost', host) ||
        !await prefs.setString('seniorPin', pin) ||
        !await prefs.setBool('demoMode', demo)) {
      throw StateError('Connection settings could not be saved');
    }
  }
}

typedef SeniorStatus = ({
  bool stand,
  bool lock,
  String language,
  String theme,
  int count,
});
typedef HomeButton = ({int page, int slot, String name, String? number});
typedef SeniorAlert = ({DateTime time, String? coordinates});
typedef SeniorSnapshot = ({
  SeniorStatus status,
  List<HomeButton> buttons,
  List<SeniorAlert> alerts,
});

class ApiFailure implements Exception {
  const ApiFailure(this.code);
  final int code;
}

class CompanionApi {
  CompanionApi(this.connection, this.client);
  final SeniorConnection connection;
  final http.Client client;
  final demoNotices = <({String sender, String message})>[];
  final _demoTime = DateTime.now().subtract(const Duration(hours: 2));

  Future<dynamic> _request(String path, [Map<String, String>? notice]) async {
    final request =
        http.Request(
            notice == null ? 'GET' : 'POST',
            Uri.parse(connection.host).replace(path: '/api/$path'),
          )
          ..followRedirects = false
          ..headers['X-TapCall-Pin'] = connection.pin;
    if (notice != null) {
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.body = jsonEncode(notice);
    }
    final response = await client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) throw ApiFailure(response.statusCode);
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  Future<SeniorStatus> status() async {
    if (connection.demo) {
      return (
        stand: true,
        lock: true,
        language: 'zh-HK',
        theme: 'light',
        count: 4,
      );
    }
    final data = await _request('status');
    if (data case {
      'connected': bool stand,
      'lockEnabled': bool lock,
      'language': String language,
      'theme': String theme,
      'totalButtons': int count,
    }) {
      return (
        stand: stand,
        lock: lock,
        language: language,
        theme: theme,
        count: count,
      );
    }
    throw const FormatException('status');
  }

  Future<List<HomeButton>> _buttons() async {
    final rows = await _request('contacts') as List;
    return rows.map((row) {
      if (row case {
        'page': int page,
        'slot': int slot,
        'name': String name,
        'type': String type,
      }) {
        return (
          page: page,
          slot: slot,
          name: name,
          number: type == 'contact' ? row['number'] as String : null,
        );
      }
      throw const FormatException('contacts');
    }).toList();
  }

  Future<List<SeniorAlert>> _alerts() async {
    final rows = await _request('sos') as List;
    return rows
        .map(
          (row) => (
            time: DateTime.parse(row['time'] as String).toLocal(),
            coordinates: row['coordinates'] as String?,
          ),
        )
        .toList();
  }

  Future<SeniorSnapshot> fetch() async {
    final current = await status();
    if (connection.demo) {
      return (
        status: current,
        buttons: [
          (page: 1, slot: 1, name: 'Mei', number: '+852 5550 0101'),
          (page: 1, slot: 2, name: 'Alex', number: '+852 5550 0102'),
          (page: 1, slot: 3, name: 'sos', number: null),
          (page: 2, slot: 1, name: 'weather', number: null),
        ],
        alerts: [(time: _demoTime, coordinates: '22.31930,114.16940')],
      );
    }
    final buttons = await _buttons();
    final alerts = await _alerts();
    return (status: current, buttons: buttons, alerts: alerts);
  }

  Future<void> sendNotice(String sender, String message) async {
    sender = sender.trim();
    message = message.trim();
    if (sender.isEmpty ||
        sender.length > 40 ||
        message.isEmpty ||
        message.length > 400) {
      throw const ApiFailure(400);
    }
    if (connection.demo) {
      demoNotices.insert(0, (sender: sender, message: message));
    } else if (await _request('notice', {'sender': sender, 'message': message})
        case {'sent': true}) {
      return;
    } else {
      throw const FormatException('notice');
    }
  }
}
