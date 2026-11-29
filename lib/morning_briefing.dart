import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'caregiver.dart' show deviceTools;
import 'preferences.dart';
import 'weather.dart';
import 'words.dart';

typedef WeatherReading = ({num temperature, num humidity});

Future<WeatherReading?> briefingWeather(SharedPreferences prefs) async {
  try {
    List<double>? position;
    if (prefs.getBool('localWeather') == true) {
      position = await deviceTools
          .invokeListMethod<double>('weatherLocation')
          .timeout(const Duration(seconds: 4));
      if (position == null) return null;
    }
    return await fetchWeather(
      coordinates: position,
    ).timeout(const Duration(seconds: 5));
  } catch (_) {
    return null;
  }
}

bool morningDue(SharedPreferences prefs, DateTime now) =>
    prefs.getBool('briefingAuto') == true &&
    now.hour >= 6 &&
    now.hour < 12 &&
    prefs.getString('briefingDay') != now.toIso8601String().split('T').first;

Future<bool> claimMorning(SharedPreferences prefs, DateTime now) async =>
    morningDue(prefs, now) &&
    await prefs.setString(
      'briefingDay',
      now.toIso8601String().split('T').first,
    );

Future<String> briefingText(
  Words w,
  DateTime now,
  WeatherReading? report,
  String custom,
) async {
  final pick = w.pick;
  final greeting = custom.trim().isNotEmpty
      ? custom.trim()
      : switch (now.hour) {
          < 12 => pick('Good morning!', '早安！', '早安！'),
          < 18 => pick('Good afternoon!', '午安！', '下午好！'),
          _ => pick('Good evening!', '晚上好！', '晚上好！'),
        };
  final format = await GlobalMaterialLocalizations.delegate.load(w.locale);
  final date = format.formatFullDate(now);
  final time = format.formatTimeOfDay(TimeOfDay.fromDateTime(now));
  return [
    greeting,
    pick(
      "Today is $date. It's $time.",
      '今天是$date，現在是$time。',
      '今天是$date，现在是$time。',
    ),
    if (report == null)
      pick('Weather is unavailable right now.', '暫時未能取得天氣資料。', '暂时未能获取天气信息。')
    else ...[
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
      else if (report.humidity < 85)
        pick(
          'A light layer should be comfortable.',
          '穿件薄外衣會較舒適。',
          '穿件薄外衣会较舒适。',
        ),
      if (report.humidity >= 85)
        pick('Consider taking an umbrella along.', '出門可以帶把傘。', '出门可以带把伞。'),
    ],
  ].join('\n');
}

class MorningBriefingSettings extends StatelessWidget {
  const MorningBriefingSettings({
    super.key,
    required this.play,
    required this.onError,
  });
  final VoidCallback play;
  final ValueChanged<String> onError;

  @override
  Widget build(BuildContext context) {
    final w = Words(context), prefs = preferences.value!;
    Future<void> save(String key, Object value) async {
      try {
        await savePreference(key, value);
      } catch (_) {
        if (context.mounted) onError(w.error);
      }
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextFormField(
          initialValue: prefs.getString('briefingGreeting') ?? '',
          maxLength: 240,
          decoration: InputDecoration(
            labelText: w.pick('Custom greeting', '自訂問候語', '自定义问候语'),
          ),
          onChanged: (value) => save('briefingGreeting', value),
        ),
        SwitchListTile(
          title: Text(
            w.pick(
              'Speak briefing automatically once each morning',
              '每天早上自動播報一次',
              '每天早上自动播报一次',
            ),
          ),
          subtitle: const Text('06:00–11:59'),
          value: prefs.getBool('briefingAuto') ?? false,
          onChanged: (value) => save('briefingAuto', value),
        ),
        FilledButton.icon(
          onPressed: play,
          icon: const Icon(Icons.volume_up),
          label: Text(w.pick('Play Briefing Now', '立即播放簡報', '立即播放简报')),
        ),
      ],
    );
  }
}
