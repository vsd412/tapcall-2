import 'package:material_ui/material_ui.dart';

import 'morning_briefing.dart';
import 'preferences.dart';
import 'voice_profiles.dart';
import 'words.dart';
import 'warm_reminders.dart';

String briefingTitle(Words words) =>
    words.pick('Check-in greeting', '簽到問候', '签到问候');

class BriefingSettings extends StatefulWidget {
  const BriefingSettings({super.key, required this.preview});
  final Future<BriefingResult?> Function(BuildContext, BriefingOptions) preview;

  @override
  State<BriefingSettings> createState() => _BriefingSettingsState();
}

class _BriefingSettingsState extends State<BriefingSettings> {
  final saved = BriefingOptions.load(preferences.value!);
  late final greeting = TextEditingController(text: saved.greeting);
  bool busy = false;
  BriefingResult? sample;

  @override
  void dispose() {
    greeting.dispose();

    super.dispose();
  }

  Future<void> submit({required bool preview}) async {
    FocusScope.of(context).unfocus();
    final w = Words(context);
    final options = BriefingOptions(greeting: greeting.text);
    void message(String text) => ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text)));
    setState(() {
      sample = null;
      busy = true;
    });
    try {
      if (preview) {
        final result = await widget.preview(context, options);
        if (mounted) sample = result;
      } else {
        await options.save();
        if (mounted) Navigator.pop(context);
      }
    } catch (_) {
      if (mounted) message(w.error);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = Words(context), p = w.pick;
    final active = feedbackProfile;
    final local = p('Local presets', '本機預設', '本地预设');
    final llm = p('Personalized LLM greeting', 'LLM 個人化問候', 'LLM 个性化问候');
    final muted = preferences.value?.getBool('speech') == false;
    return Scaffold(
      appBar: AppBar(title: Text(briefingTitle(w))),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                p(
                  'After each check-in, hear a greeting with the time and current weather. Local presets need no LLM key.',
                  '每次確認平安後，按時段和即時天氣播報問候。本機預設無需 LLM 金鑰。',
                  '每次确认平安后，按时段和实时天气播报问候。本地预设无需 LLM 密钥。',
                ),
              ),
              ListTile(
                title: Text(active == null ? local : 'LLM · ${active.name}'),
                subtitle: Text(
                  p(
                    'Change the active profile and shared feedback in Voice Assistant → LLM AI Assistant.',
                    '可在「語音助手 → LLM AI 助手」更改角色和語音回饋。',
                    '可在「语音助手 → LLM AI 助手」更改角色和语音反馈。',
                  ),
                ),
              ),
              const ReminderSettings(checkIn: true),
              const SizedBox(height: 20),
              TextField(
                controller: greeting,
                enabled: !busy,
                maxLength: 240,
                minLines: 1,
                maxLines: 4,
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  labelText: p(
                    'Local greeting (optional)',
                    '本機問候語（選填）',
                    '本地问候语（选填）',
                  ),
                ),
              ),
              if (muted)
                Text(
                  p(
                    'Speech is off. Preview shows text only.',
                    '語音已關閉，試聽只顯示文字。',
                    '语音已关闭，试听只显示文字。',
                  ),
                ),
              if (sample case final result?) ...[
                Text(
                  result.profile == null ? local : llm,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Text(result.text),
                const SizedBox(height: 12),
              ],
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 56)),
                onPressed: busy ? null : () => submit(preview: true),
                icon: const Icon(Icons.volume_up_outlined),
                label: Text(
                  busy
                      ? p('Please wait', '請稍候', '请稍候')
                      : p('Preview greeting', '試聽問候', '试听问候'),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 56)),
                onPressed: busy ? null : () => submit(preview: false),
                child: Text(w.save),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
