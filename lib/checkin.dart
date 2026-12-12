import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

enum ActivitySource { touch, call, motion, checkin }

enum CheckInEvent {
  checkin('checkin'),
  prompt('prompt'),
  inactivityAlert('inactivity_alert');

  const CheckInEvent(this.key);
  final String key;
}

typedef CheckInEntry = ({DateTime at, CheckInEvent event});

/// Each transition updates the preferences cache synchronously. The window and
/// its log share one persisted snapshot so a restart cannot split a transition.
class CheckInStore {
  CheckInStore(this.prefs, {this.now = DateTime.now}) {
    if (enabled) startedAt = now();
    final raw = prefs.get(_key);
    if (raw is! String) return;
    Map<String, dynamic> data;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      data = decoded;
    } on FormatException {
      return;
    }
    DateTime? date(String key) => DateTime.tryParse('${data[key]}');
    lastActivityAt = date('lastActivityAt');
    lastCheckIn = date('lastCheckIn');
    promptAt = date('promptAt');
    startedAt = date('startedAt') ?? startedAt;
    if (data['source'] != null) {
      lastActivitySource = ActivitySource.values
          .where((v) => v.name == data['source'])
          .firstOrNull;
    }
    alertSentForWindow = data['alertSentForWindow'] == true;
    simulated = data['simulated'] == true;
    final rows = data['history'];
    if (rows is! List) return;
    for (final row in rows) {
      if (row is! List || row.length != 2) continue;
      final at = DateTime.tryParse('${row[0]}');
      final event = CheckInEvent.values
          .where((v) => v.key == row[1])
          .firstOrNull;
      if (at != null && event != null) _history.add((at: at, event: event));
    }
  }

  static const _key = 'checkin.window.v1';
  static const hours = [6, 12, 18, 24];
  static const minutes = [5, 15, 30];
  final SharedPreferences prefs;
  final DateTime Function() now;
  DateTime? lastActivityAt, lastCheckIn, promptAt, startedAt;
  ActivitySource? lastActivitySource;
  bool alertSentForWindow = false, simulated = false;
  final _history = <CheckInEntry>[];
  List<CheckInEntry> get history => _history.reversed.toList();
  bool get enabled => prefs.getBool('checkin.enabled') ?? false;
  bool get notifySms => prefs.getBool('checkin.notifySms') ?? false;
  int get inactivityHours => prefs.getInt('checkin.inactivityHours') ?? 12;
  int get promptGraceMinutes =>
      prefs.getInt('checkin.promptGraceMinutes') ?? 15;

  Future<void> enable(bool value) async {
    startedAt = now();
    alertSentForWindow = false;
    promptAt = null;
    simulated = false;
    await Future.wait([_save(), prefs.setBool('checkin.enabled', value)]);
  }

  Future<bool> setHours(int value) {
    if (!hours.contains(value)) throw ArgumentError.value(value);
    return prefs.setInt('checkin.inactivityHours', value);
  }

  Future<bool> setGrace(int value) {
    if (!minutes.contains(value)) throw ArgumentError.value(value);
    return prefs.setInt('checkin.promptGraceMinutes', value);
  }

  Future<bool> setNotify(bool value) =>
      prefs.setBool('checkin.notifySms', value);

  DateTime? get deadline {
    if (promptAt case final at?) {
      return at.add(Duration(minutes: promptGraceMinutes));
    }
    if (!enabled || alertSentForWindow) return null;
    final baseline =
        startedAt != null &&
            (lastActivityAt == null || startedAt!.isAfter(lastActivityAt!))
        ? startedAt
        : lastActivityAt;
    return baseline?.add(Duration(hours: inactivityHours));
  }

  Future<void> activity(ActivitySource source) {
    final at = now();
    lastActivityAt = at;
    lastActivitySource = source;
    alertSentForWindow = false;
    simulated = false;
    promptAt = null;
    if (source == ActivitySource.checkin) {
      lastCheckIn = at;
      _history.add((at: at, event: CheckInEvent.checkin));
    }
    return _save();
  }

  Future<void> startPrompt({bool simulate = false}) async {
    final due = deadline;
    if (promptAt != null ||
        (!simulate && (due == null || now().isBefore(due)))) {
      return;
    }
    simulated = simulate;
    promptAt = now();
    _history.add((at: promptAt!, event: CheckInEvent.prompt));
    await _save();
  }

  Future<void> escalate(Future<void> Function(bool simulation) send) async {
    if (promptAt == null || now().isBefore(deadline!)) return;
    final demo = simulated;
    promptAt = null;
    simulated = false;
    if (!demo && alertSentForWindow) {
      await _save();
      return;
    }
    if (!demo) alertSentForWindow = true;
    _history.add((at: now(), event: CheckInEvent.inactivityAlert));
    await _save();
    if ((demo || enabled) && notifySms && (demo || alertSentForWindow)) {
      await send(demo);
    }
  }

  Future<void> clearHistory() {
    _history.clear();
    return _save();
  }

  bool _prune() {
    final count = _history.length;
    final cutoff = now().subtract(const Duration(days: 30));
    _history.removeWhere((entry) => entry.at.isBefore(cutoff));
    return count != _history.length;
  }

  Future<void> prune() async {
    if (_prune()) await _save();
  }

  Future<void> _save() async {
    _prune();
    final ok = await prefs.setString(
      _key,
      jsonEncode({
        'lastActivityAt': lastActivityAt?.toUtc().toIso8601String(),
        'source': lastActivitySource?.name,
        'startedAt': startedAt?.toUtc().toIso8601String(),
        'lastCheckIn': lastCheckIn?.toUtc().toIso8601String(),
        'promptAt': promptAt?.toUtc().toIso8601String(),
        'simulated': simulated,
        'alertSentForWindow': alertSentForWindow,
        'history': [
          for (final e in _history)
            [e.at.toUtc().toIso8601String(), e.event.key],
        ],
      }),
    );
    if (!ok) throw StateError('Check-in write failed');
  }
}
