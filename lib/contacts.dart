import 'dart:convert';
import 'dart:typed_data';

import 'caregiver.dart' show deviceTools;
import 'package:shared_preferences/shared_preferences.dart';

sealed class HomeItem {
  const HomeItem();
}

enum Utility { time, weather, sos }

final class UtilityItem extends HomeItem {
  const UtilityItem(this.action);
  final Utility action;
}

final class Person extends HomeItem {
  const Person(this.name, this.number, [this.photo]);

  final Uint8List? photo;

  final String name;
  final String number;

  static Future<Uint8List?> contactPhoto(String digits) async {
    try {
      return await deviceTools
          .invokeMethod<Uint8List>('contactPhoto', digits)
          .timeout(const Duration(seconds: 2), onTimeout: () => null);
    } on Exception {
      return null;
    }
  }

  static String? parseNumber(String input) {
    final compact = input.trim().replaceAll(RegExp(r'[\s().-]'), '');
    if (RegExp(r'^\d{8}$').hasMatch(compact)) return '852$compact';
    final digits = compact.startsWith('+')
        ? compact.substring(1)
        : compact.startsWith('00')
        ? compact.substring(2)
        : '';
    return RegExp(r'^[1-9]\d{5,14}$').hasMatch(digits) ? digits : null;
  }
}

class ContactBook {
  static const _key = 'homeTiles.v1';

  Future<List<HomeItem>> read() async {
    final prefs = await SharedPreferences.getInstance();
    final rows = prefs.getStringList(_key);
    final legacy = rows == null ? prefs.getStringList('people.v1') : null;
    final items = (rows ?? legacy ?? <String>[]).map<HomeItem>((row) {
      final data = jsonDecode(row) as Map<String, dynamic>;
      final action = data['utility'] as String?;
      if (action != null) return UtilityItem(Utility.values.byName(action));
      final image = data['photo'] as String?;
      return Person(
        data['name'] as String,
        data['number'] as String,
        image == null ? null : base64Decode(image),
      );
    }).toList();
    if (legacy != null) await write(items);
    return items;
  }

  Future<void> write(List<HomeItem> items) async {
    final prefs = await SharedPreferences.getInstance();
    final saved = await prefs.setStringList(_key, [
      for (final item in items)
        jsonEncode(switch (item) {
          Person() => {
            'name': item.name,
            'number': item.number,
            if (item.photo != null) 'photo': base64Encode(item.photo!),
          },
          UtilityItem() => {'utility': item.action.name},
        }),
    ]);
    if (!saved) throw StateError('Home tile write failed');
  }
}
