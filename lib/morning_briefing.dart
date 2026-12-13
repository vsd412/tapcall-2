import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ai_voice.dart';
import 'voice_profiles.dart';
import 'caregiver.dart' show deviceTools;
import 'preferences.dart';
import 'weather.dart';
import 'words.dart';
import 'warm_reminders.dart';

Future<WeatherReading?> briefingWeather(
  SharedPreferences prefs, {
  bool interactive = false,
}) async {
  try {
    List<double>? position;
    if (prefs.getBool('localWeather') == true) {
      if (!interactive) {
        final grants = await deviceTools.invokeMapMethod<String, dynamic>(
          'permissionStatus',
        );
        if (grants?['location'] != true) return null;
      }
      position = await deviceTools
          .invokeListMethod<double>('weatherLocation')
          .timeout(Duration(seconds: interactive ? 12 : 6));
      if (position == null || position.length != 2) return null;
    }
    return await fetchWeather(
      coordinates: position,
    ).timeout(const Duration(seconds: 8));
  } catch (_) {
    return null;
  }
}

Future<String> briefingText(
  Words w,
  DateTime now,
  WeatherReading? report,
  String custom,
) async {
  final pick = w.pick;
  final greeting = localReplies.next(ReminderGroup.time(now), w);
  final format = await GlobalMaterialLocalizations.delegate.load(w.locale);
  final date = format.formatFullDate(now);
  final time = format.formatTimeOfDay(TimeOfDay.fromDateTime(now));
  return [
    greeting,
    if (custom.trim().isNotEmpty)
      custom.trim()
    else
      localReplies.next(ReminderGroup.checkin, w),
    pick(
      "Today is $date. It's $time.",
      '今天是$date，現在是$time。',
      '今天是$date，现在是$time。',
    ),
    if (report == null)
      pick(
        'Weather is unavailable right now. Take good care of yourself.',
        '暫時未能取得天氣資料，記得照顧好自己。',
        '暂时未能获取天气信息，记得照顾好自己。',
      )
    else ...[
      if (report.sky != Sky.unknown) report.sky.label(w),
      pick(
        "It's ${report.temperature} degrees Celsius, with ${report.humidity} percent humidity.",
        '氣溫是攝氏${report.temperature}度，濕度是百分之${report.humidity}。',
        '气温是摄氏${report.temperature}度，湿度是百分之${report.humidity}。',
      ),
      localReplies.next(ReminderGroup.weather(report), w),
    ],
  ].join('\n');
}

class BriefingOptions {
  const BriefingOptions({this.greeting = ''});
  final String greeting;
  static const key = 'checkin.briefing.v1';

  static Map<String, dynamic> _read(SharedPreferences prefs) {
    try {
      return jsonDecode(prefs.getString(key) ?? '{}') as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  factory BriefingOptions.load(SharedPreferences prefs) {
    final greeting = _read(prefs)['greeting'];
    return BriefingOptions(
      greeting: greeting is String
          ? greeting
          : prefs.getString('briefingGreeting') ?? '',
    );
  }

  Future<void> save() => savePreference(
    key,
    jsonEncode({..._read(preferences.value!), 'greeting': greeting.trim()}),
    notify: false,
  );
}

typedef BriefingResult = ({
  String text,
  String language,
  VoiceProfile? profile,
});

Future<BriefingResult?> prepareBriefing({
  required BriefingOptions options,
  required DateTime now,
  required Words app,
  required AiVoiceEngine engine,
  required bool Function() current,
  Future<WeatherReading?> Function(SharedPreferences) weather = briefingWeather,
}) async {
  final prefs = preferences.value!;
  WeatherReading? report;
  try {
    final data = await weather(prefs).timeout(const Duration(seconds: 5));
    if (data != null &&
        data.temperature.isFinite &&
        data.humidity >= 0 &&
        data.humidity <= 100) {
      report = data;
    }
  } catch (_) {
    // Keep the time-based greeting even when the weather service is offline.
  }
  if (!current()) return null;
  final profile = feedbackProfile;
  if (profile != null && report != null) {
    try {
      final language = resolveVoiceLanguage(profile.language, app);
      final text = await engine.generateBriefing(
        url: profile.url,
        model: profile.model,
        key: profile.key,
        mode: profile.mode,
        personality: profile.personality,
        words: voiceWords(language, '', app),
        now: now,
        temperature: report.temperature,
        humidity: report.humidity,
        condition: report.sky == Sky.unknown ? null : report.sky.en,
        reserveTurn: reserveVoiceTurn,
      );
      if (!current()) return null;
      if (text != null) {
        return (text: text, language: language, profile: profile);
      }
    } catch (_) {
      // A broken profile or quota store must not interrupt a check-in.
    }
  }
  final language = localSpeechLanguage(app);
  final words = voiceWords(language, '', app);
  final text = await briefingText(words, now, report, options.greeting);
  return current() ? (text: text, language: language, profile: null) : null;
}
