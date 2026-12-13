import 'package:material_ui/material_ui.dart';

import 'preferences.dart';
import 'voice_profiles.dart';
import 'weather.dart';
import 'words.dart';

enum ReminderGroup {
  morning,
  afternoon,
  evening,
  night,
  cold,
  hot,
  wet,
  fog,
  mild;

  static ReminderGroup time(DateTime now) => switch (now.hour) {
    < 5 || >= 22 => night,
    < 12 => morning,
    < 18 => afternoon,
    _ => evening,
  };

  static ReminderGroup weather(WeatherReading data) {
    if (data.sky.wet || data.sky == Sky.snow) return wet;
    if (data.sky == Sky.fog || data.sky == Sky.haze) return fog;
    if (data.temperature < 20) return cold;
    if (data.temperature >= 28) return hot;
    return mild;
  }

  String label(Words w) => switch (this) {
    morning => w.pick('Morning', '早上', '早上'),
    afternoon => w.pick('Afternoon', '下午', '下午'),
    evening => w.pick('Evening', '晚上', '晚上'),
    night => w.pick('Late night', '深夜', '深夜'),
    cold => w.pick('Cool weather', '天涼', '天凉'),
    hot => w.pick('Hot weather', '炎熱', '炎热'),
    wet => w.pick('Rain or snow', '雨雪', '雨雪'),
    fog => w.pick('Fog or haze', '霧或煙霞', '雾或霾'),
    mild => w.pick('Mild weather', '溫和', '温和'),
  };

  List<String> presets(Words w) {
    final p = w.pick;
    return switch (this) {
      morning => [
        p('Good morning! Enjoy your breakfast.', '早安，慢慢享用早餐吧。', '早安，慢慢享用早餐吧。'),
        p('Good morning! I hope you slept well.', '早安，昨晚睡得好嗎？', '早安，昨晚睡得好吗？'),
        p(
          'A new day is here. Take it at your own pace.',
          '新的一天，按自己的步調慢慢來。',
          '新的一天，按自己的节奏慢慢来。',
        ),
      ],
      afternoon => [
        p(
          'Good afternoon! Enjoy a quiet break.',
          '午安，坐下來歇一歇吧。',
          '下午好，坐下来歇一歇吧。',
        ),
        p('Take a moment to relax your shoulders.', '不妨放鬆一下肩膀。', '不妨放松一下肩膀。'),
        p(
          'How about some of your favorite music?',
          '聽首喜歡的歌，輕鬆一下吧。',
          '听首喜欢的歌，轻松一下吧。',
        ),
      ],
      evening => [
        p(
          'Good evening! Take some time for yourself.',
          '晚上好，留點時間給自己吧。',
          '晚上好，留点时间给自己吧。',
        ),
        p(
          'It is evening. Remember to turn on the lights.',
          '天色漸暗，記得開燈。',
          '天色渐暗，记得开灯。',
        ),
        p('Enjoy a peaceful evening.', '祝你有個愉快的晚上。', '祝你度过一个愉快的晚上。'),
      ],
      night => [
        p('It is late. Rest well tonight.', '夜深了，早點休息吧。', '夜深了，早点休息吧。'),
        p(
          'Keep a light nearby if you get up at night.',
          '夜裏起身，記得先開燈。',
          '夜里起身，记得先开灯。',
        ),
        p('Wishing you a comfortable night.', '祝你今晚睡得安穩。', '祝你今晚睡得安稳。'),
      ],
      cold => [
        p('Take a jacket if you go out.', '外出記得帶件外套。', '出门记得带件外套。'),
        p('A warm layer might feel good today.', '今天可以多穿一件衣服。', '今天可以多穿一件衣服。'),
        p('Keep your hands and feet warm.', '記得讓手腳保持暖和。', '记得让手脚保持暖和。'),
      ],
      hot => [
        p('Keep some water handy.', '記得帶點水。', '记得带点水。'),
        p('Look for shade if you go outside.', '外出時盡量走陰涼的地方。', '出门时尽量走阴凉的地方。'),
        p(
          'Light clothes can help you stay comfortable.',
          '穿輕便透氣的衣服會舒服些。',
          '穿轻便透气的衣服会舒服些。',
        ),
      ],
      wet => [
        p('Take an umbrella if you go out.', '出門記得帶傘。', '出门记得带伞。'),
        p('Watch your step on wet paths.', '路面濕滑，慢慢走。', '路面湿滑，慢慢走。'),
        p('Choose shoes with a good grip.', '外出記得穿防滑鞋。', '出门记得穿防滑鞋。'),
      ],
      fog => [
        p(
          'Take it slowly if visibility is poor.',
          '看不清路時，記得慢慢走。',
          '看不清路时，记得慢慢走。',
        ),
        p(
          'Look both ways carefully when crossing.',
          '過馬路時留心兩邊的車。',
          '过马路时留心两边的车。',
        ),
        p(
          'Bright clothing can make you easier to see.',
          '穿鮮色衣服，讓人容易看見你。',
          '穿亮色衣服，让人容易看见你。',
        ),
      ],
      mild => [
        p(
          'Enjoy a little time by the window.',
          '不妨在窗邊坐坐，看看風景。',
          '不妨在窗边坐坐，看看风景。',
        ),
        p('If you go out, remember your keys.', '出門前記得帶鎖匙。', '出门前记得带钥匙。'),
        p(
          'Take your time with the things you enjoy.',
          '慢慢做點自己喜歡的事吧。',
          '慢慢做点自己喜欢的事吧。',
        ),
      ],
    };
  }

  String get key => 'warmReminder.$name';
  List<String> get custom => preferences.value?.getStringList(key) ?? const [];
}

class ReminderRotation {
  final _next = <ReminderGroup, int>{};

  String next(ReminderGroup group, Words words) {
    final choices = {...group.custom, ...group.presets(words)}.toList();
    final index = (_next[group] ?? 0) % choices.length;
    _next[group] = index + 1;
    return choices[index];
  }
}

const reminderProfileKey = 'warmReminder.profile';

class ReminderSettings extends StatefulWidget {
  const ReminderSettings({super.key});
  @override
  State<ReminderSettings> createState() => _ReminderSettingsState();
}

class _ReminderSettingsState extends State<ReminderSettings> {
  Future<void> edit(ReminderGroup group) async {
    final w = Words(context);
    var draft = group.custom.join('\n');
    final result = await showDialog<List<String>>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(group.label(w)),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final line in group.presets(w))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(line),
              ),
            const SizedBox(height: 12),
            TextFormField(
              initialValue: draft,
              minLines: 3,
              maxLines: 8,
              maxLength: 1200,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: w.pick('Your reminders', '自訂提示', '自定义提示'),
                helperText: w.pick('One per line', '每行一句', '每行一句'),
              ),
              onChanged: (s) => draft = s,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(w.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(
              ctx,
              draft
                  .split('\n')
                  .map((s) => s.trim())
                  .where((s) => s.isNotEmpty)
                  .toSet()
                  .toList(),
            ),
            child: Text(w.save),
          ),
        ],
      ),
    );
    if (result == null || !mounted) return;
    try {
      if (!await preferences.value!.setStringList(group.key, result)) {
        throw StateError('Save failed');
      }
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(w.error)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = Words(context), p = w.pick;
    final active = findVoiceProfile(
      preferences.value?.getString(reminderProfileKey),
    );
    final profiles = voiceProfiles;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 32),
        Text(
          p('Warm reminders', '溫馨提示', '温馨提示'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        Text(
          p(
            'After time or weather, hear a rotating reminder. Choose a category to add your own lines.',
            '報時或報天氣後，會輪流讀出提示。點選分類可加入自己的話。',
            '报时或报天气后，会轮流读出提示。点选分类可加入自己的话。',
          ),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: active?.id ?? '',
          isExpanded: true,
          decoration: InputDecoration(
            labelText: p('Reminder voice', '提示方式', '提示方式'),
            border: const OutlineInputBorder(),
          ),
          items: [
            DropdownMenuItem(
              value: '',
              child: Text(p('Local presets', '本機預設', '本地预设')),
            ),
            for (final profile in profiles)
              DropdownMenuItem(
                value: profile.id,
                enabled: externalVoiceEnabled,
                child: Text(
                  'LLM · ${profile.name}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (id) async {
            if (id == null) return;
            try {
              await savePreference(reminderProfileKey, id, notify: false);
            } catch (_) {
              if (context.mounted) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(w.error)));
              }
            }
          },
        ),
        const SizedBox(height: 10),
        Text(
          !externalVoiceEnabled || profiles.isEmpty
              ? p(
                  'Enable external LLM and save a profile in Voice Assistant to personalize reminders.',
                  '如要個人化提示，請在語音助手啟用外部 LLM 並儲存角色。',
                  '如需个性化提示，请在语音助手启用外部 LLM 并保存角色。',
                )
              : p(
                  'Only taps send time and any requested weather to the selected LLM. Uses the shared daily limit. Local reminders remain available offline.',
                  '點按時才傳送時間和所查天氣至所選 LLM，共用每日限額。離線時使用本機提示。',
                  '点击时才发送时间和所查天气到所选 LLM，共用每日限额。离线时使用本地提示。',
                ),
        ),
        for (final group in ReminderGroup.values)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(group.label(w)),
            subtitle: Text(
              group.custom.firstOrNull ?? group.presets(w).first,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => edit(group),
          ),
      ],
    );
  }
}
