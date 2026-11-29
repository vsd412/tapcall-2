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
    final raw = prefs.getString(_key);
    if (raw == null) return;
    final data = jsonDecode(raw) as Map<String, dynamic>;
    DateTime? date(String key) => DateTime.tryParse(data[key] ?? '');
    lastActivityAt = date('lastActivityAt');
    lastCheckIn = date('lastCheckIn');
    promptAt = date('promptAt');
    startedAt = date('startedAt');
    if (data['source'] != null) {
      lastActivitySource = ActivitySource.values.byName(data['source']);
    }
    alertSentForWindow = data['alertSentForWindow'] == true;
    simulated = data['simulated'] == true;
    for (final row in data['history']) {
      _history.add((
        at: DateTime.parse(row[0]),
        event: CheckInEvent.values.firstWhere((event) => event.key == row[1]),
      ));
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
    final baseline = lastActivityAt ?? startedAt;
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
    if (alertSentForWindow) {
      await _save();
      return;
    }
    alertSentForWindow = true;
    _history.add((at: now(), event: CheckInEvent.inactivityAlert));
    await _save();
    if ((demo || enabled) && notifySms && alertSentForWindow) await send(demo);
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
