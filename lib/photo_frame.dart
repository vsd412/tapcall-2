import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

class FamilyPhoto {
  const FamilyPhoto(this.id, this.path, [this.caption = '']);
  final String id, path, caption;

  bool get available => File(path).existsSync();
}

class PhotoFrameStore {
  const PhotoFrameStore(this.prefs);
  final SharedPreferences prefs;
  static const idleOptions = [1, 3, 5, 10];
  static const slideOptions = [8, 15, 30];
  static const _prefix = 'photoFrame.';
  bool get enabled => prefs.getBool('${_prefix}enabled') ?? false;
  bool get showWeather => prefs.getBool('${_prefix}showWeather') ?? true;

  int _choice(String key, List<int> options) {
    final stored = prefs.getInt('$_prefix$key');
    return options.contains(stored) ? stored! : options[1];
  }

  int get idleMinutes => _choice('idleMinutes', idleOptions);
  int get slideSeconds => _choice('slideSeconds', slideOptions);

  Future<void> _save(Future<bool> write) async {
    if (!await write) throw StateError('Photo frame preference write failed');
  }

  Future<void> setEnabled(bool value) =>
      _save(prefs.setBool('${_prefix}enabled', value));
  Future<void> setShowWeather(bool value) =>
      _save(prefs.setBool('${_prefix}showWeather', value));

  Future<void> _setChoice(String key, List<int> choices, int value) {
    if (!choices.contains(value)) throw ArgumentError.value(value);
    return _save(prefs.setInt('$_prefix$key', value));
  }

  Future<void> setIdleMinutes(int value) =>
      _setChoice('idleMinutes', idleOptions, value);
  Future<void> setSlideSeconds(int value) =>
      _setChoice('slideSeconds', slideOptions, value);

  List<FamilyPhoto> get photos => [
    for (final data
        in (prefs.getStringList('${_prefix}photos') ?? <String>[]).map(
          jsonDecode,
        ))
      if (data case {'id': String id, 'path': String path})
        FamilyPhoto(id, path, data['caption'] as String? ?? ''),
  ];

  Future<void> _write(Iterable<FamilyPhoto> items) => _save(
    prefs.setStringList('${_prefix}photos', [
      for (final item in items)
        jsonEncode({
          'id': item.id,
          'path': item.path,
          if (item.caption.isNotEmpty) 'caption': item.caption,
        }),
    ]),
  );

  Future<void> add(String path, [String caption = '']) => _write([
    ...photos,
    FamilyPhoto(
      DateTime.now().microsecondsSinceEpoch.toString(),
      path,
      caption.trim(),
    ),
  ]);
  Future<void> remove(String id) => _write(photos.where((p) => p.id != id));
  Future<void> updateCaption(String id, String caption) => _write([
    for (final p in photos)
      if (p.id == id) FamilyPhoto(id, p.path, caption.trim()) else p,
  ]);
}
