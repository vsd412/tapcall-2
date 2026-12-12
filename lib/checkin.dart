import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

enum CheckInEvent {
  checkin('checkin'),
  prompt('prompt'),
  timeout('inactivity_alert');

  const CheckInEvent(this.key);
  final String key;
}

typedef CheckInEntry = ({DateTime at, CheckInEvent event});

/// Wall-clock prompts and elapsed time since confirmation are independent.
class CheckInStore {
  CheckInStore(this.prefs, {this.now = DateTime.now}) {
    final raw = prefs.get(_key);
    if (raw is! String) return;
    try {
      final data = jsonDecode(raw);
      if (data is! Map<String, dynamic>) return;
      DateTime? date(String key) =>
          DateTime.tryParse('${data[key]}')?.toLocal();
      lastCheckIn = date('lastCheckIn');
      if (data['version'] == 2) {
        startedAt = date('startedAt');
        cursor = date('cursor');
        promptAt = date('promptAt');
        alertSentForWindow = data['alertSentForWindow'] == true;
        if (data['times'] case final List rows) {
          final valid =
              rows
                  .whereType<int>()
                  .where((m) => m >= 0 && m < 1440)
                  .toSet()
                  .toList()
                ..sort();
          if (valid.isNotEmpty) times = valid;
        }
        if (data['hours'] case final int h when h >= 1 && h <= 8760) hours = h;
        enabled = data['enabled'] == true && startedAt != null;
      }
      if (data['history'] case final List rows) {
        for (final row in rows) {
          if (row is! List || row.length != 2) continue;
          final at = DateTime.tryParse('${row[0]}');
          final event = CheckInEvent.values
              .where((v) => v.key == row[1])
              .firstOrNull;
          if (at != null && event != null) {
            _history.add((at: at.toLocal(), event: event));
          }
        }
      }
    } on FormatException {
      // Invalid stored data must never arm a real alert.
    }
  }

  static const _key = 'checkin.window.v1';
  final SharedPreferences prefs;
  final DateTime Function() now;
  DateTime? startedAt, lastCheckIn, promptAt, cursor;
  bool enabled = false, alertSentForWindow = false, simulated = false;
  int hours = 24;
  List<int> times = [540];
  final _history = <CheckInEntry>[];
  List<CheckInEntry> get history => _history.reversed.toList();

  DateTime? get baseline {
    final start = startedAt;
    if (!enabled || start == null) return null;
    return lastCheckIn?.isAfter(start) == true ? lastCheckIn : start;
  }

  DateTime? get timeoutAt => baseline?.add(Duration(hours: hours));

  DateTime? get nextPrompt {
    final after = cursor ?? baseline;
    if (!enabled || after == null) return null;
    for (final day in [0, 1]) {
      for (final m in times) {
        final at = DateTime(
          after.year,
          after.month,
          after.day + day,
          m ~/ 60,
          m % 60,
        );
        if (at.isAfter(after)) return at;
      }
    }
    return null;
  }

  Future<void> enable(bool value) {
    enabled = value;
    startedAt = cursor = now();
    alertSentForWindow = false;
    promptAt = null;
    simulated = false;
    return _save();
  }

  Future<void> setTimes(Iterable<int> values) {
    final list = values.toSet().toList()..sort();
    if (list.isEmpty || list.first < 0 || list.last >= 1440) {
      throw ArgumentError.value(values);
    }
    times = list;
    cursor = now();
    return _save();
  }

  Future<void> setHours(int value) {
    if (value < 1 || value > 8760) throw ArgumentError.value(value);
    hours = value;
    return _save();
  }

  void practice() {
    if (promptAt != null) return;
    simulated = true;
    promptAt = now();
  }

  Future<void> respond(bool confirmed) {
    if (promptAt == null) return Future.value();
    promptAt = null;
    if (simulated) {
      simulated = false;
      return Future.value();
    }
    if (confirmed) {
      lastCheckIn = cursor = now();
      alertSentForWindow = false;
      _history.add((at: lastCheckIn!, event: CheckInEvent.checkin));
    }
    return _save();
  }

  Future<void> tick() {
    final at = now();
    final next = nextPrompt;
    final deadline = timeoutAt;
    var changed = false;
    if (deadline != null && !alertSentForWindow && !at.isBefore(deadline)) {
      alertSentForWindow = true;
      _history.add((at: deadline, event: CheckInEvent.timeout));
      changed = true;
    }
    if (next != null && !next.isAfter(at)) {
      // Collapse missed slots into a single prompt on resume.
      cursor = at;
      simulated = false;
      promptAt = at;
      _history.add((at: at, event: CheckInEvent.prompt));
      changed = true;
    }
    return changed ? _save() : Future.value();
  }

  Future<void> clearHistory() {
    _history.clear();
    return _save();
  }

  bool _prune() {
    final count = _history.length;
    final cutoff = now().subtract(const Duration(days: 30));
    _history.removeWhere((e) => e.at.isBefore(cutoff));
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
        'version': 2,
        'enabled': enabled,
        'hours': hours,
        'times': times,
        'startedAt': startedAt?.toUtc().toIso8601String(),
        'cursor': cursor?.toUtc().toIso8601String(),
        'lastCheckIn': lastCheckIn?.toUtc().toIso8601String(),
        'promptAt': simulated ? null : promptAt?.toUtc().toIso8601String(),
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
