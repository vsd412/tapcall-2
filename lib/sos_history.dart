import 'dart:convert';
import 'dart:ui' show Locale;

import 'package:shared_preferences/shared_preferences.dart';

import 'words.dart';

String? formatCoordinates(List<num>? fix) {
  if (fix == null || fix.length != 2) return null;
  final lat = fix.first, lng = fix.last;
  if (!lat.isFinite || !lng.isFinite || lat.abs() > 90 || lng.abs() > 180) {
    return null;
  }
  return '${lat.toStringAsFixed(5)},${lng.toStringAsFixed(5)}';
}

String sosMessage(
  String text,
  String? coordinates, {
  Words? words,
  bool cached = false,
  int ageMinutes = 0,
}) {
  if (coordinates == null) return text;
  final w = words ?? const Words.forLocale(Locale('en'));
  final locationLabel = cached
      ? w.lastKnownLocation(ageMinutes)
      : w.pick('Current location: ', '目前位置座標：', '当前位置坐标：');
  final mapLabel = w.pick('View on map: ', '在地圖上查看位置：', '在地图上查看位置：');
  return '$text\n$locationLabel$coordinates\n${mapLabel}https://maps.google.com/?q=$coordinates';
}

class SosEntry {
  const SosEntry(this.time, {this.coordinates});
  final DateTime time;
  final String? coordinates;

  String encode() => jsonEncode({
    'time': time.microsecondsSinceEpoch,
    if (coordinates != null) 'coordinates': coordinates,
  });

  factory SosEntry.decode(String value) {
    final data = jsonDecode(value) as Map<String, dynamic>;
    return SosEntry(
      DateTime.fromMicrosecondsSinceEpoch(data['time'] as int),
      coordinates: data['coordinates'] as String?,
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
      for (final entry in (prefs.getStringList(_key) ?? []).map((row) {
        try {
          return SosEntry.decode(row);
        } catch (_) {
          return null;
        }
      }).whereType<SosEntry>())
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
        SosEntry(e.time, coordinates: coordinates)
      else
        e,
  ]);
}
