import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MedicationReminder {
  const MedicationReminder({
    required this.id,
    required this.name,
    required this.hour,
    required this.minute,
    this.enabled = true,
    this.onHome = true,
    this.dosageNote = '',
    this.missedAlertMinutes = 0,
  });
  final String id, name, dosageNote;
  final int hour, minute, missedAlertMinutes;
  final bool enabled, onHome;
  String get clock =>
      "${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}";

  DateTime scheduled(DateTime day) =>
      DateTime(day.year, day.month, day.day, hour, minute);

  MedicationReminder withEnabled(bool value) => MedicationReminder(
    id: id,
    name: name,
    hour: hour,
    minute: minute,
    dosageNote: dosageNote,
    missedAlertMinutes: missedAlertMinutes,
    enabled: value,
    onHome: onHome,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'hour': hour,
    'minute': minute,
    'enabled': enabled,
    'onHome': onHome,
    'dosageNote': dosageNote,
    'missedAlertMinutes': missedAlertMinutes,
  };

  factory MedicationReminder.fromJson(Map<String, dynamic> j) =>
      MedicationReminder(
        id: j['id'],
        name: j['name'],
        hour: j['hour'],
        minute: j['minute'],
        enabled: j['enabled'] ?? true,
        onHome: j['onHome'] ?? true,
        dosageNote: j['dosageNote'] ?? '',
        missedAlertMinutes: j['missedAlertMinutes'] ?? 0,
      );
}

enum CheckIn { taken, snoozed, missed, skipped }

String _day(DateTime d) => '${d.year}-${d.month}-${d.day}';

class MedicationEntry {
  MedicationEntry(
    this.id,
    this.name,
    this.day,
    this.status,
    this.time, {
    this.hidden = false,
  });
  final String id, name, day;
  final CheckIn status;
  final DateTime time;
  final bool hidden;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'day': day,
    'status': status.name,
    'time': time.millisecondsSinceEpoch,
    if (hidden) 'hidden': true,
  };
  factory MedicationEntry.fromJson(Map<String, dynamic> j) => MedicationEntry(
    j['id'],
    j['name'],
    j['day'],
    CheckIn.values.byName(j['status']),
    DateTime.fromMillisecondsSinceEpoch(j['time']),
    hidden: j['hidden'] == true,
  );
}

class Medications extends ChangeNotifier {
  Medications(this.prefs) {
    _reminders = _read('medications.v1', MedicationReminder.fromJson);
    _entries = _read('medicationChecks.v1', MedicationEntry.fromJson);
  }
  final SharedPreferences prefs;
  late List<MedicationReminder> _reminders;
  late List<MedicationEntry> _entries;
  Future<void> _pending = Future.value();
  List<MedicationReminder> get reminders => List.unmodifiable(_reminders);
  Iterable<MedicationEntry> get history =>
      _entries.reversed.where((e) => !e.hidden);
  bool get notifySms => prefs.getBool('medicationSms') == true;

  bool get dedicated => prefs.getBool('medicationPage') ?? true;
  Future<void> setDedicated(bool value) => _update(() async {
    if (!await prefs.setBool('medicationPage', value)) {
      throw StateError('Page save failed');
    }
    notifyListeners();
  });
  List<MedicationReminder> get home =>
      _reminders.where((r) => r.enabled && r.onHome).toList();

  bool skippedInvalidData = false;
  List<T> _read<T>(String key, T Function(Map<String, dynamic>) decode) {
    final rows = prefs.get(key);
    final result = <T>[];
    if (rows == null) return result;
    if (rows is! List) {
      skippedInvalidData = true;
      return result;
    }
    for (final row in rows) {
      try {
        final value = decode(jsonDecode(row as String) as Map<String, dynamic>);
        if (value is MedicationReminder &&
            (value.id.isEmpty ||
                value.name.trim().isEmpty ||
                value.hour < 0 ||
                value.hour > 23 ||
                value.minute < 0 ||
                value.minute > 59 ||
                !const [0, 15, 30, 60].contains(value.missedAlertMinutes))) {
          throw const FormatException('Invalid reminder');
        }
        result.add(value);
      } on FormatException {
        skippedInvalidData = true;
      } on TypeError {
        skippedInvalidData = true;
      } on ArgumentError {
        skippedInvalidData = true;
      }
    }
    return result;
  }

  Future<T> _update<T>(Future<T> Function() action) {
    final result = _pending.then((_) => action());
    _pending = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<void> _write(String key, Iterable<Map<String, dynamic>> rows) async {
    if (!await prefs.setStringList(key, rows.map(jsonEncode).toList())) {
      throw StateError('Could not save reminders');
    }
  }

  Future<void> setSms(bool enabled) => _update(() async {
    if (!await prefs.setBool('medicationSms', enabled)) {
      throw StateError('Could not save SMS preference');
    }
    notifyListeners();
  });

  Future<void> save(MedicationReminder r) => _changeSchedules(r.id, r);
  Future<void> remove(String id) => _changeSchedules(id, null);
  Future<void> _changeSchedules(String id, MedicationReminder? replacement) =>
      _update(() async {
        final next = _reminders.where((r) => r.id != id).toList();
        if (replacement != null) next.add(replacement);
        next.sort(
          (a, b) => (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute),
        );
        await _write('medications.v1', next.map((r) => r.toJson()));
        _reminders = next;
        notifyListeners();
      });

  Iterable<MedicationEntry> _dose(MedicationReminder r, DateTime date) =>
      _entries.where((e) => e.id == r.id && e.day == _day(date));
  bool taken(MedicationReminder r, DateTime date) =>
      _dose(r, date).any((e) => e.status == CheckIn.taken);

  CheckIn? completed(MedicationReminder r, DateTime date) => _dose(r, date)
      .where((e) => e.status == CheckIn.taken || e.status == CheckIn.skipped)
      .lastOrNull
      ?.status;

  DateTime dueAt(MedicationReminder r, DateTime date) {
    final snooze = _dose(
      r,
      date,
    ).where((e) => e.status == CheckIn.snoozed).lastOrNull;
    return snooze?.time.add(const Duration(minutes: 10)) ?? r.scheduled(date);
  }

  // A practice reminder can be snoozed without creating a repeating schedule.
  MedicationReminder? pendingSample(DateTime now) {
    final e = _entries.reversed
        .where((e) => e.id.startsWith('sample-'))
        .firstOrNull;
    if (e == null || e.day != _day(now) || e.status != CheckIn.snoozed) {
      return null;
    }
    return MedicationReminder(
      id: e.id,
      name: e.name,
      hour: e.time.hour,
      minute: e.time.minute,
    );
  }

  Iterable<MedicationReminder> due(DateTime now) =>
      [..._reminders, ?pendingSample(now)].where(
        (r) =>
            r.enabled &&
            completed(r, now) == null &&
            !now.isBefore(dueAt(r, now)),
      );

  Future<void> _storeEntries(List<MedicationEntry> next) async {
    await _write('medicationChecks.v1', next.map((e) => e.toJson()));
    _entries = next;
    notifyListeners();
  }

  Future<bool> checkIn(MedicationReminder r, CheckIn status, DateTime now) =>
      _update(() async {
        if (completed(r, now) != null) return false;
        await _storeEntries([
          ..._entries,
          MedicationEntry(r.id, r.name, _day(now), status, now),
        ]);
        return true;
      });

  // Persist the missed marker before logging the optional local SMS simulation.
  Future<void> checkMissed(
    DateTime now,
    Future<void> Function(MedicationReminder) notify,
  ) async {
    for (final r in reminders) {
      final send = await _update(() async {
        if (!_reminders.contains(r) ||
            !r.enabled ||
            r.missedAlertMinutes <= 0 ||
            now.isBefore(
              r.scheduled(now).add(Duration(minutes: r.missedAlertMinutes)),
            ) ||
            _dose(r, now).any((e) => e.status != CheckIn.snoozed)) {
          return false;
        }
        await _storeEntries([
          ..._entries,
          MedicationEntry(r.id, r.name, _day(now), CheckIn.missed, now),
        ]);
        return notifySms;
      });
      if (send) await notify(r);
    }
  }

  Future<void> prune(DateTime now) => _update(() async {
    final cutoff = now.subtract(const Duration(days: 30));
    final next = _entries.where((e) => !e.time.isBefore(cutoff)).toList();
    if (next.length != _entries.length) {
      await _storeEntries(next);
    } else {
      // The date changed even if no records expired. Refresh open checklists.
      notifyListeners();
    }
  });

  Future<void> clearHistory(DateTime now) => _update(() async {
    await _storeEntries([
      for (final e in _entries)
        if (e.day == _day(now))
          MedicationEntry(e.id, e.name, e.day, e.status, e.time, hidden: true),
    ]);
  });
}
