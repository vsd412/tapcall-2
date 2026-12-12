import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'caregiver.dart' show deviceTools;
import 'words.dart';

enum WatchOption { enabled, allowFindPhone, allowWatchSos }

class WatchEvent {
  const WatchEvent(this.id, this.action, this.time);
  final String id;
  final String action;
  final int time;

  factory WatchEvent.fromMap(Map data) => WatchEvent(
    data['id'] as String,
    data['action'] as String,
    data['time'] as int,
  );
  String encode() => jsonEncode({'id': id, 'action': action, 'time': time});
}

class WatchCompanion extends ChangeNotifier with WidgetsBindingObserver {
  WatchCompanion(this.prefs, {required this.confirmSos, required this.onError});
  final SharedPreferences prefs;
  final VoidCallback confirmSos;
  final VoidCallback onError;
  bool _active = false;
  Future<void> _pending = Future.value();

  bool option(WatchOption key) =>
      prefs.getBool('watch.${key.name}') ?? (key == WatchOption.allowFindPhone);
  bool get enabled => option(WatchOption.enabled);
  bool get sosAllowed => enabled && option(WatchOption.allowWatchSos);
  List<WatchEvent> get history {
    final result = <WatchEvent>[];
    for (final row in prefs.getStringList('watch.history') ?? <String>[]) {
      try {
        final decoded = jsonDecode(row);
        if (decoded is Map) result.add(WatchEvent.fromMap(decoded));
      } catch (_) {
        // Ignore malformed local history entries instead of crashing Settings.
      }
    }
    return result;
  }

  void start() {
    _active = true;
    WidgetsBinding.instance.addObserver(this);
    deviceTools.setMethodCallHandler((call) async {
      if (call.method == 'watchEventsAvailable') await refresh();
    });
    unawaited(refresh());
  }

  Future<void> refresh() async {
    try {
      await _serialize(_drain);
    } on MissingPluginException {
      // Other platforms can still use the local check-in demo.
    } catch (_) {
      if (_active) onError();
    }
  }

  Future<void> _serialize(Future<void> Function() operation) {
    final next = _pending.then((_) => operation());
    _pending = next.catchError((Object _) {});
    return next;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(refresh());
  }

  @override
  void dispose() {
    _active = false;
    WidgetsBinding.instance.removeObserver(this);
    deviceTools.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> setOption(WatchOption key, bool value) async {
    if (!await prefs.setBool('watch.${key.name}', value)) {
      throw StateError('Watch setting write failed');
    }
    if (_active) notifyListeners();
    await clearCards();
  }

  Future<void> clearCards() =>
      deviceTools.invokeMethod<void>('clearWatchNotifications');

  Future<bool> send({required bool quick, required Words words}) async {
    if (!enabled) return false;
    final p = words.pick;
    return await deviceTools.invokeMethod<bool>(
          quick ? 'sendWatchQuickCard' : 'sendWatchCheckIn',
          {
            'title': quick
                ? p('TapCall controls', 'TapCall 快捷控制', 'TapCall 快捷控制')
                : p('TapCall check-in', 'TapCall 平安確認', 'TapCall 平安确认'),
            'body': quick
                ? p('Choose a watch control.', '請選擇手錶操作。', '请选择手表操作。')
                : p('Are you OK?', '你還好嗎？', '你还好吗？'),
            'ok': p("I'm OK", '我很好', '我很好'),
            'find': p('Ring Phone', '找手機', '找手机'),
            'sos': p('Need Help (SOS)', '需要幫助', '需要帮助'),
          },
        ) ??
        false;
  }

  Future<void> simulate({required bool find}) => _serialize(() async {
    if (!enabled || (find && !option(WatchOption.allowFindPhone))) return;
    final now = DateTime.now();
    await _save([
      WatchEvent(
        'demo-${now.microsecondsSinceEpoch}',
        find ? 'find' : 'ok',
        now.millisecondsSinceEpoch,
      ),
      ...history,
    ]);
    if (find) {
      await deviceTools.invokeMethod('speak', {
        'text': 'TapCall phone is right here!',
      });
    }
  });

  Future<void> _save(List<WatchEvent> events) async {
    if (!await prefs.setStringList(
      'watch.history',
      events.take(30).map((e) => e.encode()).toList(),
    )) {
      throw StateError('Watch history write failed');
    }
    if (_active) notifyListeners();
  }

  Future<void> clearHistory() => _serialize(() async {
    await _drain();
    await _save([]);
  });

  Future<void> _drain() async {
    if (!_active ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    List<String> ack = [];
    while (_active) {
      final rows = await deviceTools.invokeListMethod<dynamic>(
        'drainWatchEvents',
        {'retain': true, 'ack': ack},
      );
      if (rows == null || rows.isEmpty) return;
      final batch = rows.cast<Map>().map(WatchEvent.fromMap).toList();
      final previous = history;
      final seen = previous.map((e) => e.id).toSet();
      final fresh = batch.where((e) => seen.add(e.id)).toList();
      if (fresh.isNotEmpty) {
        await _save([...fresh.reversed, ...previous]);
        if (_active && sosAllowed && fresh.any((e) => e.action == 'sos')) {
          confirmSos();
        }
      }
      ack = batch.map((e) => e.id).toList();
    }
  }
}
