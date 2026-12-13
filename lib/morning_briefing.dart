import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ai_voice.dart';
import 'voice_profiles.dart';
import 'caregiver.dart' show deviceTools;
import 'preferences.dart';
import 'weather.dart';
import 'words.dart';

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
  final greeting = switch (now.hour) {
    < 5 => pick("It's still early. Take it easy.", '天還沒亮，慢慢來。', '天还没亮，慢慢来。'),
    < 12 => pick('Good morning!', '早安！', '早安！'),
    < 18 => pick('Good afternoon!', '午安！', '下午好！'),
    < 22 => pick('Good evening!', '晚上好！', '晚上好！'),
    _ => pick('Wishing you a restful night.', '夜深了，祝你睡個好覺。', '夜深了，祝你睡个好觉。'),
  };
  final format = await GlobalMaterialLocalizations.delegate.load(w.locale);
  final date = format.formatFullDate(now);
  final time = format.formatTimeOfDay(TimeOfDay.fromDateTime(now));
  return [
    greeting,
    if (custom.trim().isNotEmpty)
      custom.trim()
    else if (now.hour >= 5 && now.hour < 22)
      pick("It's good to hear from you.", '知道你平安，真開心。', '知道你平安，真开心。'),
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
      if (report.temperature < 20)
        pick('Take a jacket if you go out.', '外出時記得帶件外套。', '外出时记得带件外套。')
      else if (report.temperature >= 28)
        pick(
          'Wear light clothing and keep some water handy.',
          '穿輕便的衣服，帶點水。',
          '穿轻便的衣服，带点水。',
        )
      else if (!report.sky.wet && report.humidity < 85)
        pick(
          'A light layer should be comfortable.',
          '穿件薄外衣會較舒適。',
          '穿件薄外衣会较舒适。',
        ),
      if (report.sky.wet || report.sky == Sky.unknown && report.humidity >= 85)
        pick('Consider taking an umbrella along.', '出門可以帶把傘。', '出门可以带把伞。'),
    ],
  ].join('\n');
}

class BriefingOptions {
  const BriefingOptions({
    this.useLlm = false,
    this.profileId,
    this.custom = false,
    this.persona = '',
    this.greeting = '',
  });

  final bool useLlm, custom;
  final String? profileId;
  final String persona, greeting;
  static const key = 'checkin.briefing.v1';

  factory BriefingOptions.load(SharedPreferences prefs) {
    try {
      final raw = prefs.getString(key);
      if (raw == null) {
        return BriefingOptions(
          greeting: prefs.getString('briefingGreeting') ?? '',
        );
      }
      final data = jsonDecode(raw) as Map;
      return BriefingOptions(
        useLlm: data['llm'] == true,
        profileId: data['profile'],
        custom: data['custom'] == true,
        persona: data['persona'] ?? '',
        greeting: data['greeting'] ?? '',
      );
    } catch (_) {
      return const BriefingOptions();
    }
  }

  Future<void> save() => savePreference(
    key,
    jsonEncode({
      'llm': useLlm,
      'profile': profileId,
      'custom': custom,
      'persona': persona.trim(),
      'greeting': greeting.trim(),
    }),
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
  if (options.useLlm && report != null) {
    try {
      final profile = findVoiceProfile(options.profileId);
      if (profile != null &&
          externalVoiceEnabled &&
          (!options.custom || options.persona.trim().isNotEmpty)) {
        final language = resolveVoiceLanguage(profile.language, app);
        final text = await engine.generateBriefing(
          url: profile.url,
          model: profile.model,
          key: profile.key,
          mode: profile.mode,
          personality: options.custom ? options.persona : profile.personality,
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
