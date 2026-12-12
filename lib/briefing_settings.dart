import 'package:material_ui/material_ui.dart';

import 'morning_briefing.dart';
import 'preferences.dart';
import 'voice_profiles.dart';
import 'words.dart';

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
  late final persona = TextEditingController(text: saved.persona);
  late bool useLlm = saved.useLlm, custom = saved.custom;
  late String? profileId = findVoiceProfile(saved.profileId)?.id;
  bool busy = false;
  BriefingResult? sample;

  @override
  void dispose() {
    greeting.dispose();
    persona.dispose();
    super.dispose();
  }

  Future<void> submit({required bool preview}) async {
    FocusScope.of(context).unfocus();
    final w = Words(context);
    final options = BriefingOptions(
      useLlm: useLlm,
      profileId: profileId,
      custom: custom,
      persona: persona.text,
      greeting: greeting.text,
    );
    void message(String text) => ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text)));
    if (useLlm && custom && persona.text.trim().isEmpty) {
      message(w.pick('Enter a personality first.', '請先輸入角色性格。', '请先输入角色性格。'));
      return;
    }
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
    final profiles = voiceProfiles;
    final ready = externalVoiceEnabled && profiles.isNotEmpty;
    final valid = !useLlm || (ready && profileId != null);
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
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(llm),
                subtitle: Text(useLlm ? p('On', '已開啟', '已开启') : local),
                value: useLlm,
                onChanged: busy
                    ? null
                    : (v) => setState(() {
                        useLlm = v;
                        sample = null;
                      }),
              ),
              if (useLlm) ...[
                if (!ready)
                  Text(
                    p(
                      'Enable external LLM and save a profile in Voice Assistant first. Local presets are used until then.',
                      '請先在語音助手啟用外部 LLM 並儲存角色。未設定前使用本機預設。',
                      '请先在语音助手启用外部 LLM 并保存角色。未设置前使用本地预设。',
                    ),
                  )
                else ...[
                  DropdownButtonFormField<String>(
                    initialValue: profileId,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: p(
                        'Voice assistant profile',
                        '語音助手角色',
                        '语音助手角色',
                      ),
                      border: const OutlineInputBorder(),
                    ),
                    items: [
                      for (final profile in profiles)
                        DropdownMenuItem(
                          value: profile.id,
                          child: Text(
                            profile.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: busy
                        ? null
                        : (id) => setState(() {
                            profileId = id;
                            sample = null;
                          }),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(p('Custom personality', '自訂性格', '自定义性格')),
                    subtitle: Text(
                      p(
                        'Keep the selected connection and voice. Only the greeting personality changes.',
                        '沿用所選角色的連線及聲音，只改變問候時的性格。',
                        '沿用所选角色的连接和声音，只改变问候时的性格。',
                      ),
                    ),
                    value: custom,
                    onChanged: busy
                        ? null
                        : (v) => setState(() {
                            custom = v;
                            sample = null;
                          }),
                  ),
                  if (custom)
                    TextField(
                      controller: persona,
                      enabled: !busy,
                      maxLength: 400,
                      minLines: 2,
                      maxLines: 5,
                      decoration: InputDecoration(
                        border: const OutlineInputBorder(),
                        labelText: p('Personality', '角色性格', '角色性格'),
                        hintText: p(
                          'Warm and gentle, like an old friend',
                          '像老朋友一樣溫柔親切',
                          '像老朋友一样温柔亲切',
                        ),
                      ),
                    ),
                  Text(
                    p(
                      'Greetings and previews send time, weather and personality to the selected LLM and share the daily limit. If unavailable, local presets take over.',
                      '問候和試聽會傳送時間、天氣和性格提示至所選 LLM，並共用每日限額。無法使用時改用本機預設。',
                      '问候和试听会发送时间、天气和性格提示到所选 LLM，并共用每日限额。无法使用时改用本地预设。',
                    ),
                  ),
                ],
              ],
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
                onPressed: busy || !valid ? null : () => submit(preview: true),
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
                onPressed: busy || !valid ? null : () => submit(preview: false),
                child: Text(w.save),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
