import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

sealed class HomeItem {
  const HomeItem();
}

enum Utility { time, weather, sos, voiceAssistant, timeWeather }

final class UtilityItem extends HomeItem {
  const UtilityItem(this.action, {this.profileId});
  final String? profileId;
  @override
  bool operator ==(Object other) =>
      other is UtilityItem &&
      action == other.action &&
      profileId == other.profileId;
  @override
  int get hashCode => Object.hash(action, profileId);
  final Utility action;
}

enum AvatarShape { circle, roundedSquare }

final class Person extends HomeItem {
  const Person(
    this.name,
    this.number, [
    this.photo,
    this.avatarShape = AvatarShape.circle,
  ]);

  final AvatarShape avatarShape;
  final Uint8List? photo;

  final String name;
  final String number;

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
    var retired = false;
    final items = (rows ?? legacy ?? <String>[])
        .map<HomeItem?>((row) {
          try {
            final data = jsonDecode(row) as Map<String, dynamic>;
            final action = data['utility'] as String?;
            if (action == 'checkIn' || action == 'medications') {
              retired = true;
              return null;
            }
            if (action != null) {
              return UtilityItem(
                Utility.values.byName(action),
                profileId: data['profileId'],
              );
            }
            final image = data['photo'] as String?;
            return Person(
              data['name'] as String,
              data['number'] as String,
              image == null ? null : base64Decode(image),
              data['avatarShape'] == 'roundedSquare'
                  ? AvatarShape.roundedSquare
                  : AvatarShape.circle,
            );
          } catch (_) {
            return null;
          }
        })
        .whereType<HomeItem>()
        .toList();
    if (legacy != null) await write(items);
    if (retired && rows != null) {
      await prefs.setStringList(
        _key,
        rows.where((row) {
          try {
            final action = jsonDecode(row)['utility'];
            return action != 'checkIn' && action != 'medications';
          } catch (_) {
            return true;
          }
        }).toList(),
      );
    }
    return items;
  }

  Future<void> write(List<HomeItem> items) async {
    final prefs = await SharedPreferences.getInstance();
    final saved = await prefs.setStringList(_key, [
      for (final item in items)
        jsonEncode(switch (item) {
          Person() => {
            'name': item.name,
            'avatarShape': item.avatarShape.name,
            'number': item.number,
            if (item.photo != null) 'photo': base64Encode(item.photo!),
          },
          UtilityItem() => {
            'utility': item.action.name,
            if (item.profileId != null) 'profileId': item.profileId,
          },
        }),
    ]);
    if (!saved) throw StateError('Home tile write failed');
  }
}
