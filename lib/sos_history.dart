import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

String? formatCoordinates(List<num>? fix) {
  if (fix == null || fix.length != 2) return null;
  final lat = fix.first, lng = fix.last;
  if (!lat.isFinite || !lng.isFinite || lat.abs() > 90 || lng.abs() > 180) {
    return null;
  }
  return '${lat.toStringAsFixed(5)},${lng.toStringAsFixed(5)}';
}

String sosMessage(String text, String? coordinates) => coordinates == null
    ? text
    : '$text\n$coordinates\nhttps://maps.google.com/?q=$coordinates';

class SosEntry {
  const SosEntry(this.time, {this.coordinates, this.number, this.draft});
  final DateTime time;
  final String? coordinates, number, draft;

  String encode() => jsonEncode({
    'time': time.microsecondsSinceEpoch,
    if (coordinates != null) 'coordinates': coordinates,
    if (number != null) 'number': number,
    if (draft != null) 'draft': draft,
  });

  factory SosEntry.decode(String value) {
    final data = jsonDecode(value) as Map<String, dynamic>;
    return SosEntry(
      DateTime.fromMicrosecondsSinceEpoch(data['time'] as int),
      coordinates: data['coordinates'] as String?,
      number: data['number'] as String?,
      draft: data['draft'] as String?,
    );
  }
}

class SosHistory {
  SosHistory(this.prefs);
  final SharedPreferences prefs;
  static const _key = 'sosHistory';
  int get days => prefs.getInt('sosRetention') ?? 30;

  List<SosEntry> entries({DateTime? now}) {
    final cutoff = (now ?? DateTime.now()).subtract(Duration(days: days));
    return [
      for (final entry in (prefs.getStringList(_key) ?? []).map(
        SosEntry.decode,
      ))
        if (days == 0 || !entry.time.isBefore(cutoff)) entry,
    ];
  }

  Future<bool> _write(List<SosEntry> entries) =>
      prefs.setStringList(_key, entries.map((e) => e.encode()).toList());

  Future<bool> prune() {
    final retained = entries();
    if (retained.length == (prefs.getStringList(_key)?.length ?? 0)) {
      return Future.value(true);
    }
    return _write(retained);
  }

  Future<bool> add(SosEntry entry) => _write([entry, ...entries()]);
  Future<bool> clear() => prefs.remove(_key);

  Future<bool> locate(SosEntry target, String coordinates) => _write([
    for (final e in entries())
      if (e.time == target.time)
        SosEntry(
          e.time,
          coordinates: coordinates,
          draft: e.draft,
          number: e.number,
        )
      else
        e,
  ]);
}
