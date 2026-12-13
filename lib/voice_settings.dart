import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'ai_voice.dart';
import 'caregiver.dart' show deviceTools;
import 'avatar.dart';
import 'contacts.dart';
import 'photo_cropper.dart';
import 'package:image_picker/image_picker.dart';
import 'preferences.dart';
import 'ui_sheets.dart';
import 'voice_profiles.dart';
import 'words.dart';

class VoiceLanguageChoices extends StatelessWidget {
  const VoiceLanguageChoices({super.key, required this.onChanged});
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final w = Words(context);
    final selected = preferences.value?.getString('voiceLanguage') ?? 'auto';
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final entry in {
          'auto': w.pick('Auto', '自動', '自动'),
          'zh-CN': '普通话',
          'zh-HK': '粵語',
          'en-US': 'English',
        }.entries)
          ChoiceChip(
            label: Text(entry.value),
            selected: selected == entry.key,
            onSelected: onChanged == null ? null : (_) => onChanged!(entry.key),
          ),
      ],
    );
  }
}

String languageDisplayName(String tag, Words w) => switch (tag) {
  'en-US' => 'English',
  'zh-HK' => '粵語',
  'zh-CN' => '普通话',
  _ => w.pick('Follow app', '跟隨應用程式', '跟随应用'),
};

String _pitchDescriptor(double value, Words w) {
  if (value <= 0.90) return w.pick('Lower', '偏低', '偏低');
  if (value >= 1.10) return w.pick('Higher', '偏高', '偏高');
  return w.pick('Normal', '标准', '标准');
}

String _rateDescriptor(double value, Words w) {
  if (value <= 0.85) return w.pick('Slower', '偏慢', '偏慢');
  if (value >= 1.05) return w.pick('Faster', '偏快', '偏快');
  return w.pick('Normal', '适中', '适中');
}

Future<void> previewVoiceSample(
  BuildContext context, {
  required String language,
  required String voiceName,
  required double pitch,
  required double rate,
}) async {
  final w = Words(context);
  final words = voiceWords(language, '', w);
  try {
    await deviceTools.invokeMethod('preview', {
      'text': words.pick('Hello, how are you today?', '你好，今日好嗎？', '你好，今天好吗？'),
      'language': words.pick('en-US', 'zh-HK', 'zh-CN'),
      'voice': voiceName,
      'forceLanguage': voiceName.isEmpty,
      'pitch': pitch,
      'rate': rate,
    });
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            w.pick(
              'Install an offline voice in Android settings.',
              '請在 Android 設定安裝離線語音。',
              '请在 Android 设置安装离线语音。',
            ),
          ),
        ),
      );
    }
  }
}

Future<VoiceTonePreset?> showVoiceToneEditor(
  BuildContext context, {
  VoiceTonePreset? initial,
  required Map<String, String> voices,
  String previewLanguage = 'auto',
}) {
  return showTapCallSheet<VoiceTonePreset>(
    context: context,
    maxHeightFactor: 0.76,
    builder: (_) => _VoiceToneEditorSheet(
      initial: initial,
      voices: voices,
      previewLanguage: previewLanguage,
    ),
  );
}

class _VoiceToneEditorSheet extends StatefulWidget {
  const _VoiceToneEditorSheet({
    required this.initial,
    required this.voices,
    required this.previewLanguage,
  });
  final VoiceTonePreset? initial;
  final Map<String, String> voices;
  final String previewLanguage;

  @override
  State<_VoiceToneEditorSheet> createState() => _VoiceToneEditorSheetState();
}

class _VoiceToneEditorSheetState extends State<_VoiceToneEditorSheet> {
  final form = GlobalKey<FormState>();
  late final nameController = TextEditingController(
    text: widget.initial?.name ?? '',
  );
  late final pitchNotifier = ValueNotifier<double>(
    widget.initial?.pitch ?? 1.0,
  );
  late final rateNotifier = ValueNotifier<double>(widget.initial?.rate ?? 0.90);
  late String selectedVoice = widget.initial?.voiceName ?? '';

  @override
  void dispose() {
    nameController.dispose();
    pitchNotifier.dispose();
    rateNotifier.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!form.currentState!.validate()) return;
    final preset = VoiceTonePreset(
      id: widget.initial != null && !widget.initial!.builtIn
          ? widget.initial!.id
          : 'tone_${DateTime.now().microsecondsSinceEpoch}',
      name: nameController.text.trim(),
      voiceName: selectedVoice,
      pitch: pitchNotifier.value,
      rate: rateNotifier.value,
    );
    await saveCustomTonePreset(preset);
    if (mounted) Navigator.pop(context, preset);
  }

  @override
  Widget build(BuildContext context) {
    final w = Words(context);
    final voiceOptions = <String, String>{
      '': w.pick('Auto by language', '按語言自動選擇', '按语言自动选择'),
      if (selectedVoice.isNotEmpty && !widget.voices.containsKey(selectedVoice))
        selectedVoice: selectedVoice,
      ...widget.voices,
    };

    return KeyboardInsetPadding(
      bottom: 20,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        w.pick('Create Voice Tone', '新增音色方案', '新建音色方案'),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    CloseButton(onPressed: () => Navigator.pop(context)),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: nameController,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText: w.pick('Tone name', '音色名稱', '音色名称'),
                    hintText: w.pick('e.g. Gentle Slow', '例如：溫柔慢速', '例如：温柔慢速'),
                  ),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? w.pick('Enter a tone name.', '請輸入音色名稱。', '请输入音色名称。')
                      : null,
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: selectedVoice,
                  isExpanded: true,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText: w.pick('Base system voice', '底層系統語音', '底层系统语音'),
                  ),
                  items: [
                    for (final entry in voiceOptions.entries)
                      DropdownMenuItem(
                        value: entry.key,
                        child: Text(
                          entry.value,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => selectedVoice = v);
                  },
                ),
                const SizedBox(height: 16),
                ValueListenableBuilder<double>(
                  valueListenable: pitchNotifier,
                  builder: (context, pitch, _) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            w.pick('Pitch', '音調', '音调'),
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          Text(
                            '${pitch.toStringAsFixed(2)}x · ${_pitchDescriptor(pitch, w)}',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ],
                      ),
                      Slider(
                        value: pitch,
                        min: 0.75,
                        max: 1.35,
                        divisions: 12,
                        onChanged: (v) => pitchNotifier.value = v,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                ValueListenableBuilder<double>(
                  valueListenable: rateNotifier,
                  builder: (context, rate, _) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            w.pick('Speaking speed', '語速', '语速'),
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          Text(
                            '${rate.toStringAsFixed(2)}x · ${_rateDescriptor(rate, w)}',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ],
                      ),
                      Slider(
                        value: rate,
                        min: 0.65,
                        max: 1.25,
                        divisions: 12,
                        onChanged: (v) => rateNotifier.value = v,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.volume_up_outlined),
                        label: Text(w.pick('Preview', '試聽', '试听')),
                        onPressed: () => previewVoiceSample(
                          context,
                          language: widget.previewLanguage,
                          voiceName: selectedVoice,
                          pitch: pitchNotifier.value,
                          rate: rateNotifier.value,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        icon: const Icon(Icons.check),
                        label: Text(w.pick('Save Tone', '儲存音色', '保存音色')),
                        onPressed: _save,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class VoiceSettings extends StatefulWidget {
  const VoiceSettings({super.key, required this.simulate, this.picker});
  final ImagePicker? picker;
  final VoidCallback simulate;
  @override
  State<VoiceSettings> createState() => _VoiceSettingsState();
}

class _VoiceSettingsState extends State<VoiceSettings> {
  bool savingExternal = false;
  late bool accepted = voiceConnection['privacyAccepted'] == true;
  late bool external = externalVoiceEnabled;
  late final limitController = TextEditingController(
    text: (preferences.value?.getInt('voiceDailyLimit') ?? 30).toString(),
  );
  Map<String, String> voices = {};
  final limitFocus = FocusNode();
  bool limitEdited = false;
  void commitLimit() {
    if (!limitEdited) return;
    limitEdited = false;
    final parsed = int.tryParse(limitController.text);
    if (parsed != null) {
      savePreference('voiceDailyLimit', parsed, notify: false);
    }
  }

  void limitFocusChanged() {
    if (!limitFocus.hasFocus) commitLimit();
  }

  @override
  void dispose() {
    commitLimit();
    limitFocus.removeListener(limitFocusChanged);
    limitFocus.dispose();
    limitController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    limitFocus.addListener(limitFocusChanged);
    migrateVoiceProfiles().then((_) {
      if (mounted) setState(() {});
    });
    _loadVoices();
  }

  Future<void> _loadVoices() async {
    try {
      final loaded = await deviceTools.invokeMapMethod<String, String>(
        'voices',
      );
      if (mounted) setState(() => voices = loaded ?? {});
    } catch (_) {}
  }

  Future<bool> store(String key, Object value) async {
    try {
      await savePreference(key, value);
      if (mounted) setState(() {});
      return true;
    } catch (_) {
      // SharedPreferences updates its in-memory cache before the platform write.
      try {
        await preferences.value?.reload();
      } catch (_) {}
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(Words(context).error)));
      }
      return false;
    }
  }

  Future<void> changeExternal(bool value) async {
    if (savingExternal) return;
    setState(() => savingExternal = true);
    try {
      if (!await store(
        'voiceConnection',
        jsonEncode({
          ...voiceConnection,
          'externalEnabled': value,
          'privacyAccepted': accepted,
        }),
      )) {
        return;
      }
      await store('voiceExternalEnabled', value);
    } finally {
      if (mounted) {
        setState(() {
          savingExternal = false;
          accepted = voiceConnection['privacyAccepted'] == true;
          external = externalVoiceEnabled;
        });
      }
    }
  }

  Future<void> remove(VoiceProfile profile) async {
    final rows = voiceProfiles..removeWhere((p) => p.id == profile.id);
    if (!await store('voiceProfiles', jsonEncode(rows))) return;
    if (preferences.value?.getString('voiceActiveProfileId') == profile.id) {
      await store('voiceActiveProfileId', rows.firstOrNull?.id ?? '');
    }
    if (preferences.value?.getString('voiceAlwaysListenProfileId') ==
        profile.id) {
      await store('voiceAlwaysListenProfileId', '');
    }
  }

  Future<void> _openProfileEditor(VoiceProfile initial) async {
    final saved = await showTapCallSheet<VoiceProfile>(
      context: context,
      maxHeightFactor: 0.78,
      builder: (_) => _VoiceProfileEditorSheet(
        initial: initial,
        picker: widget.picker,
        voices: voices,
        canTestConnection: voiceCommandsEnabled && external && accepted,
      ),
    );
    if (saved == null || !mounted) return;
    final rows = voiceProfiles;
    final index = rows.indexWhere((v) => v.id == saved.id);
    if (index < 0) {
      rows.add(saved);
    } else {
      rows[index] = saved;
    }
    if (!await store('voiceProfiles', jsonEncode(rows))) return;
    if (rows.length == 1 && !await store('voiceActiveProfileId', saved.id)) {
      return;
    }
    if (!await store(
      'voiceConnection',
      jsonEncode({'externalEnabled': external, 'privacyAccepted': accepted}),
    )) {
      return;
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            Words(context).pick('Assistant saved.', '助手已儲存。', '助手已保存。'),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = Words(context), p = preferences.value!;
    final profiles = voiceProfiles;
    final activeId =
        p.getString('voiceActiveProfileId') ?? profiles.firstOrNull?.id ?? '';

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (!voiceCommandsEnabled)
          ListTile(
            leading: const Icon(Icons.pause_circle_outline),
            title: Text(
              w.pick(
                'Voice Assistant is off. Settings are saved, but the LLM is paused.',
                '語音助手已關閉，設定會保留，LLM 暫停使用。',
                '语音助手已关闭，设置会保留，LLM 暂停使用。',
              ),
            ),
          ),
        Card(
          color: Theme.of(context).colorScheme.secondaryContainer,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.privacy_tip_outlined),
                  title: Text(
                    w.pick('Privacy and your provider', '私隱與服務供應商', '隐私与服务提供商'),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      w.pick(
                        'External AI assistants are optional. When you ask a profile about time or weather, it receives the device time and any requested weather report. When enabled, your spoken text and assistant instructions go directly to your chosen provider or self-hosted server. The app team does not host, route, store or handle this data. Your API key stays on this device. Billing, uptime and privacy terms are solely between you and your provider. Saved contacts, phone numbers and past conversations are never uploaded.',
                        '外部 AI 助手屬自選功能。向角色查詢時間或天氣時，會提供手機時間及所查天氣資料。啟用後，本次說話文字及助手指示會直接傳給所選供應商或自設伺服器。應用程式團隊不託管、轉送、儲存或處理這些資料。金鑰僅留在此裝置。費用、服務可用性及私隱條款由你與供應商自行約定。已儲存的聯絡人名單、電話號碼及對話記錄永不上傳。',
                        '外部 AI 助手为可选功能。向角色询问时间或天气时，会提供手机时间和所查天气信息。启用后，本次语音文字及助手指示会直接发送给所选提供商或自建服务器。应用团队不托管、转发、存储或处理这些数据。密钥仅保留在此设备。费用、服务可用性和隐私条款完全由你与提供商约定。已保存的联系人列表、电话号码和历史对话永不上传。',
                      ),
                    ),
                  ),
                ),
                const Divider(height: 16),
                CheckboxListTile(
                  value: accepted,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(
                    w.pick(
                      'I understand spoken text goes directly to my chosen provider and is not handled by the app team.',
                      '我明白語音文字直接送往所選供應商，應用程式團隊不會處理。',
                      '我了解语音文字直接发送给所选提供商，应用团队不会处理。',
                    ),
                  ),
                  onChanged: savingExternal
                      ? null
                      : (v) async {
                          setState(() {
                            accepted = v == true;
                            if (!accepted) external = false;
                          });
                          await changeExternal(external);
                        },
                ),
                SwitchListTile(
                  title: Text(
                    w.pick(
                      'Enable external LLM (companion chat)',
                      '啟用外部 LLM（AI 對話）',
                      '启用外部 LLM（AI 对话）',
                    ),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    external
                        ? w.pick(
                            'The selected profile enhances Voice Assistant replies.',
                            '已開啟。語音助手會使用所選角色回覆。',
                            '已开启。语音助手会使用所选角色回复。',
                          )
                        : w.pick(
                            'Off. Saved assistants stay paused and use 0 tokens.',
                            '已關閉。已儲存的助手會暫停，不消耗任何 Token。',
                            '已关闭。已保存的助手会暂停，不消耗任何 Token。',
                          ),
                  ),
                  value: external,
                  onChanged: accepted && !savingExternal
                      ? changeExternal
                      : null,
                ),
                SwitchListTile(
                  value: llmFeedbackEnabled,
                  title: Text(
                    w.pick(
                      'Use the LLM for other spoken feedback',
                      '由 LLM 接管其他功能的語音回饋',
                      '由 LLM 接管其他功能的语音反馈',
                    ),
                  ),
                  subtitle: Text(
                    w.pick(
                      'Time, weather and check-in greetings use the active profile and share its daily limit. Local presets work when off or unavailable.',
                      '報時、天氣及簽到問候會把時間和相關天氣傳給使用中的角色，共用每日限額。關閉或連線失敗時使用本機預設。',
                      '报时、天气和签到问候会把时间和相关天气发给当前角色，共用每日限额。关闭或连接失败时使用本地预设。',
                    ),
                  ),
                  onChanged: external
                      ? (v) => store('voiceLlmFeedback', v)
                      : null,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ListTile(
                  title: Text(
                    w.pick('Saved AI Assistants', '已儲存的 AI 助手', '已保存的 AI 助手'),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    w.pick(
                      'Create different assistants with their own personality, language and voice tone.',
                      '可建立多個不同個性、語言與音色的助手，方便長輩切換聊天。',
                      '可创建多个不同性格、语言与音色的助手，方便长辈切换聊天。',
                    ),
                  ),
                ),
                if (profiles.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    child: Text(
                      w.pick(
                        'No AI assistants yet. Tap below to add one.',
                        '尚未新增 AI 助手，點下方按鈕建立第一個。',
                        '还没有 AI 助手，点击下方按钮创建第一个。',
                      ),
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  )
                else
                  for (final profile in profiles)
                    ListTile(
                      leading: VoiceProfileAvatar(profile, size: 44),
                      title: Text(
                        profile.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        profile.personality.trim().isNotEmpty
                            ? profile.personality.trim()
                            : w.pick(
                                'No personality set',
                                '未設定個性指示',
                                '未设置性格指示',
                              ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => store('voiceActiveProfileId', profile.id),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (profile.id == activeId)
                            Icon(
                              Icons.check_circle,
                              color: Theme.of(context).colorScheme.primary,
                              semanticLabel: w.pick('Active', '使用中', '使用中'),
                            ),
                          IconButton(
                            tooltip: w.pick('Edit', '編輯', '编辑'),
                            icon: const Icon(Icons.edit_outlined),
                            onPressed: () => _openProfileEditor(profile),
                          ),
                          IconButton(
                            tooltip: w.pick('Delete', '刪除', '删除'),
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => remove(profile),
                          ),
                        ],
                      ),
                    ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: FilledButton.tonalIcon(
                    onPressed: () => _openProfileEditor(
                      VoiceProfile(
                        id: DateTime.now().microsecondsSinceEpoch.toString(),
                        name: w.pick('Companion', '貼心助手', '贴心助手'),
                      ),
                    ),
                    icon: const Icon(Icons.add),
                    label: Text(
                      w.pick('Add AI Assistant', '新增 AI 助手', '添加 AI 助手'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            children: [
              ListTile(
                title: Text(
                  w.pick('API Usage Safeguards', 'API 用量保護', 'API 用量保护'),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  w.pick(
                    'Limit daily external AI turns to avoid unexpected token charges.',
                    '限制每日外部 AI 請求次數，避免意外消耗過多 Token 用量。',
                    '限制每日外部 AI 请求次数，避免意外消耗过多 Token 用量。',
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: TextFormField(
                  controller: limitController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(5),
                  ],
                  decoration: InputDecoration(
                    labelText: w.pick(
                      'Daily external turn limit',
                      '每日外部請求上限',
                      '每日外部请求上限',
                    ),
                    helperText: w.pick(
                      'Enter a number (0 = unlimited).',
                      '輸入數字（0 表示無限制）。',
                      '输入数字（0 表示无限制）。',
                    ),
                    suffixText: w.pick('turns/day', '次/日', '次/天'),
                  ),
                  focusNode: limitFocus,
                  onChanged: (_) => limitEdited = true,
                  onFieldSubmitted: (_) => commitLimit(),
                ),
              ),
              ListTile(
                title: Text(
                  '${w.pick('Used today', '今日已用', '今日已用')}: $dailyVoiceCount',
                ),
                trailing: TextButton(
                  onPressed: () => store('voiceDailyCount', 0),
                  child: Text(w.pick('Reset', '重設', '重置')),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _VoiceProfileEditorSheet extends StatefulWidget {
  const _VoiceProfileEditorSheet({
    required this.initial,
    required this.voices,
    this.picker,
    required this.canTestConnection,
  });
  final VoiceProfile initial;
  final Map<String, String> voices;
  final ImagePicker? picker;
  final bool canTestConnection;

  @override
  State<_VoiceProfileEditorSheet> createState() =>
      _VoiceProfileEditorSheetState();
}

class _VoiceProfileEditorSheetState extends State<_VoiceProfileEditorSheet> {
  final form = GlobalKey<FormState>();
  late final name = TextEditingController(text: widget.initial.name);
  late final personality = TextEditingController(
    text: widget.initial.personality,
  );
  late final url = TextEditingController(text: widget.initial.url);
  late final model = TextEditingController(text: widget.initial.model);
  late final keyField = TextEditingController(text: widget.initial.key);
  bool busy = false;
  late Uint8List? photo = widget.initial.photo;
  late AvatarShape shape = widget.initial.avatarShape;
  Future<void> choosePhoto() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final result = await chooseAvatarPhoto(
        context,
        shape,
        picker: widget.picker,
        maxSize: 1600,
      );
      if (result != null && mounted) {
        setState(() {
          photo = result.bytes;
          shape = result.shape;
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(Words(context).error)));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  late String icon = widget.initial.icon;
  late int color = widget.initial.color;
  late String language = widget.initial.language;
  late String toneId = _resolveInitialToneId(widget.initial);
  late String voiceName = widget.initial.voiceName;
  late double pitch = widget.initial.pitch;
  late double rate = widget.initial.rate;
  late VoiceEndpointMode mode = widget.initial.mode;
  bool visible = false;
  bool testing = false;
  VoiceConnectionStatus? result;

  static String _resolveInitialToneId(VoiceProfile p) {
    if (findTonePreset(p.toneId) != null) return p.toneId;
    for (final preset in allTonePresets) {
      if (preset.voiceName == p.voiceName &&
          (preset.pitch - p.pitch).abs() < 0.01 &&
          (preset.rate - p.rate).abs() < 0.01) {
        return preset.id;
      }
    }
    return builtInTonePresets.first.id;
  }

  @override
  void dispose() {
    name.dispose();
    personality.dispose();
    url.dispose();
    model.dispose();
    keyField.dispose();
    super.dispose();
  }

  void _selectTone(String id) {
    final preset = findTonePreset(id);
    if (preset == null) return;
    setState(() {
      toneId = preset.id;
      voiceName = preset.voiceName;
      pitch = preset.pitch;
      rate = preset.rate;
    });
  }

  Future<void> _createNewTone() async {
    final created = await showVoiceToneEditor(
      context,
      voices: widget.voices,
      previewLanguage: language,
    );
    if (created != null && mounted) {
      _selectTone(created.id);
    }
  }

  void _save() {
    if (!form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    Navigator.pop(
      context,
      VoiceProfile(
        id: widget.initial.id,
        name: name.text.trim(),
        photo: photo,
        avatarShape: shape,
        icon: icon,
        color: color,
        personality: personality.text.trim(),
        mode: mode,
        url: chatEndpoint(url.text),
        model: chatModel(url.text, model.text),
        key: keyField.text.trim(),
        language: language,
        toneId: toneId,
        voiceName: voiceName,
        pitch: pitch,
        rate: rate,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = Words(context);
    final presets = allTonePresets;
    final currentToneId = presets.any((t) => t.id == toneId)
        ? toneId
        : presets.first.id;

    return KeyboardInsetPadding(
      bottom: 20,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        w.pick('AI Assistant Profile', '編輯 AI 助手', '编辑 AI 助手'),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    CloseButton(onPressed: () => Navigator.pop(context)),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  w.pick('Appearance & Personality', '外觀與性格', '外观与性格'),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: name,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText: w.pick('Name', '名稱', '名称'),
                  ),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? w.pick('Enter a name', '請輸入名稱', '请输入名称')
                      : null,
                ),
                const SizedBox(height: 12),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    VoiceProfileAvatar(
                      VoiceProfile(
                        id: widget.initial.id,
                        photo: photo,
                        avatarShape: shape,
                        icon: icon,
                        color: color,
                      ),
                      size: 64,
                    ),
                    OutlinedButton.icon(
                      onPressed: busy ? null : choosePhoto,
                      icon: const Icon(Icons.photo_library_outlined),
                      label: Text(w.pick('Choose Photo', '從相簿選擇頭像', '从相册选择头像')),
                    ),
                    if (photo != null)
                      TextButton.icon(
                        onPressed: () => setState(() => photo = null),
                        icon: const Icon(Icons.close),
                        label: Text(w.pick('Remove Photo', '移除頭像', '移除头像')),
                      ),
                  ],
                ),
                AvatarShapeSelector(shape, (s) => setState(() => shape = s)),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final e in profileIcons.entries)
                      ChoiceChip(
                        label: Icon(e.value, size: 20, semanticLabel: e.key),
                        selected: icon == e.key,
                        onSelected: (_) => setState(() => icon = e.key),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 4,
                  children: [
                    for (final c in profileColors)
                      IconButton(
                        icon: Icon(
                          color == c ? Icons.check_circle : Icons.circle,
                          color: Color(c),
                          size: 28,
                        ),
                        onPressed: () => setState(() => color = c),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: personality,
                  maxLines: 3,
                  maxLength: 400,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText: w.pick(
                      'Personality / Instructions',
                      '個性與對話指示',
                      '性格与对话指示',
                    ),
                    hintText: w.pick(
                      'Warm and patient, short simple sentences.',
                      '親切耐心，語句簡短易懂。',
                      '亲切耐心，语句简短易懂。',
                    ),
                  ),
                ),
                const Divider(height: 24),
                Text(
                  w.pick('Language & Voice Tone', '語言與音色', '语言与音色'),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: language,
                  isExpanded: true,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText: w.pick('Language', '語言', '语言'),
                  ),
                  items: [
                    for (final tag in profileLanguages)
                      DropdownMenuItem(
                        value: tag,
                        child: Text(languageDisplayName(tag, w)),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => language = v);
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: currentToneId,
                  isExpanded: true,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText: w.pick('Voice tone preset', '音色方案', '音色方案'),
                  ),
                  items: [
                    for (final preset in presets)
                      DropdownMenuItem(
                        value: preset.id,
                        child: Text(
                          '${preset.label(w)} (${preset.pitch.toStringAsFixed(2)}x / ${preset.rate.toStringAsFixed(2)}x)',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) _selectTone(v);
                  },
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.volume_up_outlined),
                      label: Text(w.pick('Preview Voice', '試聽音色', '试听音色')),
                      onPressed: () => previewVoiceSample(
                        context,
                        language: language,
                        voiceName: voiceName,
                        pitch: pitch,
                        rate: rate,
                      ),
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.tune),
                      label: Text(
                        w.pick('New Custom Tone', '新建自訂音色', '新建自定义音色'),
                      ),
                      onPressed: _createNewTone,
                    ),
                  ],
                ),
                const Divider(height: 24),
                Text(
                  w.pick('Model Connection', '模型連線設定', '模型连接设置'),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 10),
                SegmentedButton<VoiceEndpointMode>(
                  segments: [
                    ButtonSegment(
                      value: VoiceEndpointMode.cloud,
                      label: Text(
                        w.pick(
                          'Cloud API (HTTPS)',
                          '雲端 API (HTTPS)',
                          '云端 API (HTTPS)',
                        ),
                      ),
                    ),
                    ButtonSegment(
                      value: VoiceEndpointMode.lan,
                      label: Text(
                        w.pick('Local server (LAN)', '區域網路 (LAN)', '局域网 (LAN)'),
                      ),
                    ),
                  ],
                  selected: {mode},
                  onSelectionChanged: (v) => setState(() => mode = v.single),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: url,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText: w.pick(
                      'Provider endpoint URL',
                      '服務商端點網址',
                      '服务商端点地址',
                    ),
                    hintText: mode == VoiceEndpointMode.cloud
                        ? 'https://api.example.com/v1/chat/completions'
                        : 'http://192.168.1.20:11434/v1/chat/completions',
                  ),
                  validator: (v) => validVoiceUrl(v ?? '', mode)
                      ? null
                      : w.pick(
                          'Enter a valid URL for this mode.',
                          '請輸入適用網址。',
                          '请输入适用地址。',
                        ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: model,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText: w.pick('Model name', '模型名稱', '模型名称'),
                    hintText: 'your-model-name',
                  ),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? w.pick('Enter a model name.', '請輸入模型名稱。', '请输入模型名称。')
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: keyField,
                  obscureText: !visible,
                  enableSuggestions: false,
                  autocorrect: false,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText: mode == VoiceEndpointMode.cloud
                        ? 'API Key'
                        : w.pick(
                            'API Key (optional)',
                            'API 金鑰（自選）',
                            'API 密钥（可选）',
                          ),
                    suffixIcon: IconButton(
                      icon: Icon(
                        visible ? Icons.visibility_off : Icons.visibility,
                      ),
                      onPressed: () => setState(() => visible = !visible),
                    ),
                  ),
                  validator: (v) =>
                      mode == VoiceEndpointMode.cloud &&
                          (v == null || v.trim().isEmpty)
                      ? w.pick('Enter an API key.', '請輸入金鑰。', '请输入密钥。')
                      : null,
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: testing || !widget.canTestConnection
                            ? null
                            : () async {
                                setState(() => testing = true);
                                final value = await const AiVoiceEngine()
                                    .testConnection(
                                      url: url.text,
                                      model: model.text,
                                      key: keyField.text,
                                      mode: mode,
                                    );
                                if (mounted) {
                                  setState(() {
                                    testing = false;
                                    result = value.status;
                                  });
                                }
                              },
                        child: Text(w.pick('Test Connection', '測試連線', '测试连接')),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: _save,
                        child: Text(w.pick('Save Profile', '儲存助手', '保存助手')),
                      ),
                    ),
                  ],
                ),
                if (testing) ...[
                  const SizedBox(height: 10),
                  const LinearProgressIndicator(),
                ],
                if (result != null) ...[
                  const SizedBox(height: 10),
                  Card(
                    color: result == VoiceConnectionStatus.ok
                        ? Theme.of(context).colorScheme.primaryContainer
                        : Theme.of(context).colorScheme.errorContainer,
                    child: ListTile(
                      dense: true,
                      leading: Icon(
                        result == VoiceConnectionStatus.ok
                            ? Icons.check_circle_outline
                            : Icons.error_outline,
                      ),
                      title: Text(switch (result!) {
                        VoiceConnectionStatus.ok => w.pick(
                          'Connection successful',
                          '連線成功',
                          '连接成功',
                        ),
                        VoiceConnectionStatus.missingConfig => w.pick(
                          'Complete the connection settings',
                          '請填妥設定',
                          '请填写完整设置',
                        ),
                        VoiceConnectionStatus.invalidUrl => w.pick(
                          'Invalid endpoint URL',
                          '網址無效',
                          '地址无效',
                        ),
                        VoiceConnectionStatus.unauthorized => w.pick(
                          'Invalid API key',
                          '金鑰無效',
                          '密钥无效',
                        ),
                        VoiceConnectionStatus.badModelOrEndpoint => w.pick(
                          'Model or URL not found',
                          '找不到模型或網址',
                          '找不到模型或地址',
                        ),
                        VoiceConnectionStatus.rateLimited => w.pick(
                          'Too many requests. Try again later.',
                          '請求過多，請稍後重試。',
                          '请求过多，请稍后重试。',
                        ),
                        VoiceConnectionStatus.timeout => w.pick(
                          'Connection timed out',
                          '連線逾時',
                          '连接超时',
                        ),
                        VoiceConnectionStatus.networkError => w.pick(
                          'Network error',
                          '網絡錯誤',
                          '网络错误',
                        ),
                        VoiceConnectionStatus.invalidFormat => w.pick(
                          'Invalid response format',
                          '回應格式無效',
                          '响应格式无效',
                        ),
                      }),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
