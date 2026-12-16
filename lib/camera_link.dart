import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'words.dart';

class CameraLink extends ChangeNotifier {
  CameraLink(this.prefs, this.alert);
  final SharedPreferences prefs;
  final bool Function(String id, bool suspect) alert;
  static const _device = MethodChannel('tapcall/device');
  Map<Object?, Object?> data = {};
  bool _disposed = false, _reading = false;
  int _revision = 0;
  String? _seen;
  Timer? _timer;
  bool get active => data['active'] == true;
  bool get trial => data['trial'] == true;
  String get recipient => prefs.getString('sos') ?? '';
  bool get shadow => prefs.getBool('fall.shadow') == true;
  bool get eligible =>
      !shadow && RegExp(r'^[1-9][0-9]{5,14}$').hasMatch(recipient);
  String get board => prefs.getString('board') ?? '';
  bool get armed =>
      eligible &&
      board.isNotEmpty &&
      prefs.getString('video.number') == recipient &&
      prefs.getString('video.board') == board &&
      prefs.getBool('fall.stand') == true;
  bool get includeSuspects => armed && prefs.getBool('video.suspects') == true;
  String? _wirelessId;

  Future<void> disarm() async {
    await prefs.remove('video.number');
    await prefs.remove('video.board');
    await prefs.remove('video.suspects');
    if (_wirelessId != null && active) await stop();
    if (!_disposed) notifyListeners();
  }

  Future<void> arm(String number, String stand, bool suspects) async {
    if (!eligible || recipient != number || board.isEmpty || board != stand) {
      return;
    }
    await prefs.remove('video.number');
    if (!await prefs.setString('video.board', stand) ||
        !await prefs.setBool('video.suspects', suspects)) {
      return;
    }
    await prefs.setString('video.number', number);
    if (!_disposed) notifyListeners();
  }

  Future<String?> pairing(
    String action, {
    String ip = '',
    String label = '',
  }) async {
    if (_disposed && action != 'Cancel') return null;
    try {
      return await _device.invokeMethod<String>('cameraLink$action', {
        'ip': ip,
        if (label.isNotEmpty) 'label': label,
      });
    } catch (_) {
      return null;
    }
  }

  Future<void> fetch(String id, int score, Words w) async {
    if (_disposed ||
        !armed ||
        active ||
        (score != 100 && !(score == 1 && includeSuspects))) {
      return;
    }
    _wirelessId = id;
    await _request('Wifi', {
      'id': id,
      'score': score,
      'number': recipient,
      'fall': w.pick(
        'A fall was detected. Please check on me.',
        '偵測到跌倒，請聯絡我確認平安。',
        '检测到摔倒，请联系我确认平安。',
      ),
      'suspect': w.pick(
        'I may have fallen. Please check on me.',
        '我可能跌倒了，請聯絡我確認平安。',
        '我可能摔倒了，请联系我确认平安。',
      ),
    });
  }

  Future<void> start({
    required bool test,
    required int pre,
    required bool suspects,
    required String number,
    required String fall,
    required String suspect,
  }) async {
    if (_disposed || active || (!test && (!eligible || number != recipient))) {
      return;
    }
    _seen = null;
    _wirelessId = null;
    await _request('Start', {
      'trial': test,
      'pre': pre,
      'suspects': suspects,
      'number': test ? '' : number,
      'fall': fall,
      'suspect': suspect,
    });
  }

  Future<void> stop() => _request('Stop');
  Future<void> decide(String id, bool send) => _request('Decision', {
    'id': id,
    'number': recipient,
    'send':
        send &&
        eligible &&
        recipient == data['number'] &&
        !trial &&
        (_wirelessId == null || (_wirelessId == id && armed)),
  });

  Future<void> _poll() async {
    if (_reading || _disposed) return;
    _reading = true;
    try {
      if (active &&
          !trial &&
          (!eligible ||
              recipient != data['number'] ||
              (_wirelessId != null && !armed))) {
        await stop();
      } else {
        await _request('Status');
      }
    } finally {
      _reading = false;
    }
  }

  Future<void> _request(String action, [Map<String, Object>? args]) async {
    if (_disposed) return;
    final revision = ++_revision;
    Map<Object?, Object?> next;
    try {
      next =
          await _device.invokeMapMethod<Object?, Object?>(
            'cameraLink$action',
            args,
          ) ??
          {};
    } catch (_) {
      if (action == 'Status') return;
      next = {'state': 'failed'};
    }
    if (_disposed || revision != _revision) return;
    final changed = !mapEquals(data, next);
    data = next;
    if (active || ['preparing', 'pending'].contains(data['delivery'])) {
      _timer ??= Timer.periodic(
        const Duration(milliseconds: 500),
        (_) => unawaited(_poll()),
      );
    } else {
      _timer?.cancel();
      _timer = null;
    }
    if (changed) notifyListeners();
    final id = data['id'];
    if (id is String && id != _seen && !trial) {
      _seen = id;
      if (!eligible ||
          recipient != data['number'] ||
          !alert(id, data['kind'] == 'suspect')) {
        unawaited(decide(id, false));
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    if (active) {
      unawaited(
        _device.invokeMethod<void>('cameraLinkStop').catchError((_) {}),
      );
    }
    super.dispose();
  }
}
