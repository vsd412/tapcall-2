import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final preferences = ValueNotifier<SharedPreferences?>(null);
const locales = [
  Locale('en'),
  Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant', countryCode: 'HK'),
  Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans', countryCode: 'CN'),
];

Future<void> savePreference(
  String key,
  Object value, {
  bool notify = true,
}) async {
  final prefs = preferences.value!;
  if (key == 'sos' &&
      value != prefs.getString(key) &&
      prefs.containsKey('video.number')) {
    await prefs.remove('video.number');
  }
  final ok = switch (value) {
    bool v => await prefs.setBool(key, v),
    int v => await prefs.setInt(key, v),
    double v => await prefs.setDouble(key, v),
    String v => await prefs.setString(key, v),
    _ => false,
  };
  if (!ok) throw StateError('Preference write failed');
  if (notify) appearance.value++;
}

final appearance = ValueNotifier<int>(0);
