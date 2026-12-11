import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'ai_voice.dart' show formatWakePhrases, parseWakePhrases;
import 'preferences.dart';
import 'words.dart';
import 'contact_tile.dart' show IconBadge;
import 'permissions.dart';
import 'settings_hub.dart';
import 'sos_log_view.dart';
import 'ui_sheets.dart';
import 'voice_profiles.dart';
import 'voice_settings.dart'
    show languageDisplayName, previewVoiceSample, showVoiceToneEditor;

const deviceTools = MethodChannel('tapcall/device');

class SettingsButton extends StatefulWidget {
  const SettingsButton({
    super.key,
    required this.seconds,
    required this.label,
    required this.hint,
    required this.open,
  });
  final int seconds;
  final String label;
  final VoidCallback hint, open;
  @override
  State<SettingsButton> createState() => _SettingsButtonState();
}

class _SettingsButtonState extends State<SettingsButton>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) cancel();
  }

  late final progress = AnimationController(vsync: this);
  Timer? timer;
  int? pointer;
  void cancel() {
    timer?.cancel();
    pointer = null;
    progress.reset();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Tooltip(
    message: widget.label,
    triggerMode: TooltipTriggerMode.manual,
    child: Semantics(
      label: widget.label,
      button: true,
      onTap: widget.seconds == 0 ? widget.open : widget.hint,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) {
          if (pointer != null) return;
          pointer = e.pointer;
          if (widget.seconds > 0) {
            final delay = Duration(seconds: widget.seconds);
            progress.duration = delay;
            progress.forward(from: 0);
            timer = Timer(delay, () {
              pointer = null;
              widget.open();
            });
          }
        },
        onPointerMove: (e) {
          if (pointer == e.pointer &&
              !const Rect.fromLTWH(0, 0, 48, 48).contains(e.localPosition)) {
            cancel();
          }
        },
        onPointerCancel: (e) => cancel(),
        onPointerUp: (e) {
          if (pointer != e.pointer) return;
          cancel();
          if (widget.seconds == 0) {
            widget.open();
          } else {
            widget.hint();
          }
        },
        child: SizedBox.square(
          dimension: 48,
          child: Stack(
            alignment: Alignment.center,
            children: [
              const Icon(Icons.settings_outlined),
              AnimatedBuilder(
                animation: progress,
                builder: (_, child) => progress.value == 0
                    ? const SizedBox.shrink()
                    : SizedBox.square(
                        dimension: 42,
                        child: CircularProgressIndicator(
                          value: progress.value,
                          strokeWidth: 3,
                          strokeCap: StrokeCap.round,
                          backgroundColor: Theme.of(
                            context,
                          ).colorScheme.outlineVariant,
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class CaregiverOptions extends StatefulWidget {
  const CaregiverOptions({
    super.key,
    required this.people,
    required this.section,
    required this.boardControl,
    this.openVoiceAssistant,
    this.openFeedbackItems,
    this.simulateVoice,
    required this.onError,
  });
  final SettingsSection section;
  final Widget boardControl;
  final VoidCallback? openVoiceAssistant;
  final VoidCallback? openFeedbackItems;
  final VoidCallback? simulateVoice;
  final Map<String, String> people;
  final void Function(String) onError;
  @override
  State<CaregiverOptions> createState() => _Options();
}

class _Options extends State<CaregiverOptions> {
  Map<String, String> voices = {};
  Map<dynamic, dynamic>? speechStatus;
  final wakeController = TextEditingController();
  bool wakeEdited = false;
  bool wakeInitialized = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.section == SettingsSection.speech && !wakeInitialized) {
      wakeInitialized = true;
      wakeController.text = formatWakePhrases(
        preferences.value?.getString('voiceWakeWord') ??
            Words(context).pick('Assistant', '助手', '助手'),
      );
    }
  }

  final wakeFocus = FocusNode();

  void formatWakeField() {
    if (!wakeFocus.hasFocus) normalizeWakeText();
  }

  void normalizeWakeText() {
    final formatted = formatWakePhrases(wakeController.text);
    if (wakeEdited) {
      wakeEdited = false;
      savePreference('voiceWakeWord', formatted, notify: false);
    }
    if (wakeController.text != formatted) {
      wakeController.value = TextEditingValue(
        text: formatted,
        selection: TextSelection.collapsed(offset: formatted.length),
      );
    }
  }

  @override
  void dispose() {
    if (wakeEdited) {
      savePreference(
        'voiceWakeWord',
        formatWakePhrases(wakeController.text),
        notify: false,
      );
    }
    wakeFocus.removeListener(formatWakeField);
    wakeFocus.dispose();
    wakeController.dispose();
    super.dispose();
  }

  bool requestingSms = false;

  Future<void> editSms() async {
    final w = Words(context);
    final saved = await showTapCallDialog<String>(
      context: context,
      builder: (_) => _SmsEditor(
        initial:
            preferences.value?.getString('smsMessage') ?? w.defaultSosMessage,
      ),
    );
    if (saved != null) await savePreference('smsMessage', saved);
  }

  Future<void> enableSms(bool enabled) async {
    if (!enabled) {
      await savePreference('smsEnabled', false);
      return;
    }
    setState(() => requestingSms = true);
    try {
      if ((preferences.value?.getString('smsMessage') ?? '').isEmpty) {
        await editSms();
      }
      if (!mounted ||
          (preferences.value?.getString('smsMessage') ?? '').isEmpty) {
        return;
      }
      if (await deviceTools.invokeMethod<bool>('allowSms') == true) {
        await savePreference('smsEnabled', true);
      } else if (mounted) {
        widget.onError(
          Words(context).pick(
            'SMS permission is off. SOS calling is available.',
            '未授予短訊權限，仍可撥打緊急通話。',
            '未授予短信权限，仍可拨打紧急通话。',
          ),
        );
      }
    } on PlatformException {
      if (mounted) widget.onError(Words(context).error);
    } finally {
      if (mounted) setState(() => requestingSms = false);
    }
  }

  @override
  void initState() {
    super.initState();
    wakeFocus.addListener(formatWakeField);
    if (widget.section == SettingsSection.speech) loadVoices();
  }

  Future<void> loadVoices() async {
    try {
      await migrateVoiceProfiles();
      final result = await deviceTools.invokeMapMethod<String, String>(
        'voices',
      );
      if (mounted) setState(() => voices = result ?? {});
    } on PlatformException {
      if (mounted) widget.onError(Words(context).error);
    } on MissingPluginException {
      return;
    }
    try {
      final status = await deviceTools.invokeMapMethod('speechStatus');
      if (mounted) setState(() => speechStatus = status);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final w = Words(context), p = preferences.value!;
    final pick = w.pick;
    Widget choice(String title, String key, List<String> items) => ListTile(
      title: Text(title),
      subtitle: DropdownButtonFormField<int>(
        isExpanded: true,
        initialValue: p.getInt(key) ?? 0,
        items: [
          for (int i = 0; i < items.length; i++)
            DropdownMenuItem(value: i, child: Text(items[i])),
        ],
        onChanged: (v) => savePreference(key, v!),
      ),
    );
    Widget strings(String title, String key, Map<String, String> options) =>
        ListTile(
          title: Text(title),
          subtitle: DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: options.containsKey(p.getString(key))
                ? p.getString(key)
                : '',
            items: [
              for (final e in options.entries)
                DropdownMenuItem(
                  value: e.key,
                  child: Text(e.value, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => savePreference(key, v!),
          ),
        );
    final system = pick('Follow system', '跟隨系統', '跟随系统');
    final lock = p.getBool('lock') ?? true, seconds = p.getInt('hold') ?? 2;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Column(
            children: [
              if (widget.section == SettingsSection.lock) ...[
                SwitchListTile(
                  title: Text(
                    w.pick(
                      'Require a hold to open Settings',
                      '按住以開啟設定',
                      '按住以打开设置',
                    ),
                  ),
                  value: lock,
                  onChanged: (v) => savePreference('lock', v),
                ),
                ListTile(
                  title: Text(
                    pick(
                      'Hold for $seconds seconds',
                      '按住 $seconds 秒',
                      '按住 $seconds 秒',
                    ),
                  ),
                  subtitle: Slider(
                    min: 1,
                    max: 5,
                    divisions: 4,
                    value: seconds.toDouble(),
                    onChanged: lock
                        ? (v) => savePreference('hold', v.round())
                        : null,
                  ),
                ),
              ],
              if (widget.section == SettingsSection.appearance) ...[
                choice(pick('Appearance', '外觀', '外观'), 'theme', [
                  system,
                  pick('Light', '淺色', '浅色'),
                  pick('Dark / Night', '深色／夜間', '深色／夜间'),
                ]),
                choice(pick('Language', '語言', '语言'), 'language', [
                  system,
                  'English',
                  '繁體中文',
                  '简体中文',
                ]),
              ],
              if (widget.section == SettingsSection.feedbackEvents)
                Card(
                  child: Column(
                    children: [
                      for (final category in SpeechCategory.values)
                        SwitchListTile(
                          title: Text(switch (category) {
                            SpeechCategory.page => pick(
                              'Page switching',
                              '切換頁面',
                              '切换页面',
                            ),
                            SpeechCategory.call => pick(
                              'Calling contacts',
                              '撥打聯絡人',
                              '呼叫联系人',
                            ),
                            SpeechCategory.utility => pick(
                              'Time & weather buttons',
                              '報時與天氣按鍵',
                              '报时与天气按键',
                            ),
                            SpeechCategory.sos => pick(
                              'SOS announcements',
                              'SOS 緊急播報',
                              'SOS 紧急播报',
                            ),
                            SpeechCategory.assistant => pick(
                              'Voice assistant replies',
                              '語音助手回覆',
                              '语音助手回复',
                            ),
                            SpeechCategory.notice => pick(
                              'Notices & lock hints',
                              '系統提示與防誤觸提示',
                              '系统提示与防误触提示',
                            ),
                          }),
                          subtitle: category == SpeechCategory.page
                              ? Text(
                                  pick(
                                    'Announce page number when switching pages',
                                    '切換頁面時播報頁碼',
                                    '切换页面时播报页码',
                                  ),
                                )
                              : null,
                          value: speechCategoryEnabled(category),
                          onChanged: (v) =>
                              savePreference('speech.${category.name}', v),
                        ),
                    ],
                  ),
                ),
              if (widget.section == SettingsSection.speech) ...[
                Builder(
                  builder: (context) {
                    final spokenLanguage = localSpeechLanguage(w);
                    final enabledCount = SpeechCategory.values
                        .where(speechCategoryEnabled)
                        .length;
                    final presets = allTonePresets;
                    final savedToneId = p.getString('voiceToneId') ?? '';
                    final selectedTone =
                        findTonePreset(savedToneId) ?? builtInTonePresets.first;
                    final activeVoiceName = p.getString('voice') ?? '';
                    final activePitch =
                        p.getDouble('voicePitch') ?? selectedTone.pitch;
                    final activeRate =
                        p.getDouble('voiceRate') ?? selectedTone.rate;
                    final commandsOn = p.getBool('voiceAssistant') == true;
                    final alwaysListen = p.getBool('voiceAlwaysListen') == true;
                    final wakeEnabled =
                        p.getBool('voiceWakeWordEnabled') ?? true;
                    final profiles = voiceProfiles;
                    final aiOn = externalVoiceEnabled;
                    final alwaysProfileId =
                        profiles.any(
                          (v) =>
                              v.id == p.getString('voiceAlwaysListenProfileId'),
                        )
                        ? p.getString('voiceAlwaysListenProfileId')!
                        : '';

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    pick('Spoken feedback', '語音提示', '语音提示'),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Text(
                                    pick(
                                      'Read button names, time and announcements aloud.',
                                      '朗讀按鍵名稱、時間及重要提示。',
                                      '朗读按键名称、时间及重要提示。',
                                    ),
                                  ),
                                  value: p.getBool('speech') ?? true,
                                  onChanged: (v) async {
                                    await savePreference('speech', v);
                                    if (!v) {
                                      await deviceTools.invokeMethod('stop');
                                    }
                                  },
                                ),
                                const Divider(),
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    pick(
                                      'Customize spoken items',
                                      '自訂語音提示項目',
                                      '自定义语音提示项目',
                                    ),
                                  ),
                                  subtitle: Text(
                                    enabledCount == 6
                                        ? pick(
                                            'All 6 on',
                                            '全部 6 項已開啟',
                                            '全部 6 项已开启',
                                          )
                                        : pick(
                                            '$enabledCount of 6 on',
                                            '已開啟 $enabledCount / 6 項',
                                            '已开启 $enabledCount / 6 项',
                                          ),
                                  ),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: widget.openFeedbackItems,
                                ),
                                const Divider(),
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    pick('Response speed', '語音回應速度', '语音响应速度'),
                                  ),
                                  subtitle: Text(
                                    pick(
                                      'How quickly the assistant responds after you pause speaking.',
                                      '調整您停頓後助手回應的快慢。',
                                      '调整您停顿后助手响应的快慢。',
                                    ),
                                  ),
                                ),
                                SegmentedButton<String>(
                                  showSelectedIcon: false,
                                  segments: [
                                    ButtonSegment(
                                      value: 'fast',
                                      label: Text(pick('Fast', '較快', '较快')),
                                    ),
                                    ButtonSegment(
                                      value: 'balanced',
                                      label: Text(pick('Balanced', '適中', '适中')),
                                    ),
                                    ButtonSegment(
                                      value: 'patient',
                                      label: Text(pick('Slower', '較慢', '较慢')),
                                    ),
                                  ],
                                  selected: {voiceResponseSpeed},
                                  onSelectionChanged: (v) => savePreference(
                                    'voiceResponseSpeed',
                                    v.single,
                                  ),
                                ),
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    pick(
                                      'Enable voice commands',
                                      '啟用本機語音指令',
                                      '启用本地语音指令',
                                    ),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Text(
                                    pick(
                                      'Calls, time, weather and SOS run locally without external AI.',
                                      '致電、報時、查天氣與 SOS 均在手機本地完成，無需外部 AI。',
                                      '呼叫、报时、查天气与 SOS 均在手机本地完成，无需外部 AI。',
                                    ),
                                  ),
                                  value: commandsOn,
                                  onChanged: (v) =>
                                      savePreference('voiceAssistant', v),
                                ),
                                const SizedBox(height: 8),
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    pick(
                                      'Show response subtitles',
                                      '顯示語音回覆字幕',
                                      '显示语音回复字幕',
                                    ),
                                  ),
                                  subtitle: Text(
                                    pick(
                                      'Display a floating translucent subtitle bar on screen.',
                                      '在畫面顯示半透明懸浮字幕，不遮擋主畫面按鍵。',
                                      '在屏幕显示半透明悬浮字幕，不遮挡主屏按键。',
                                    ),
                                  ),
                                  value: p.getBool('voiceSubtitles') ?? true,
                                  onChanged: (v) =>
                                      savePreference('voiceSubtitles', v),
                                ),
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    pick(
                                      'Allow local command fallback',
                                      '允許使用本機指令後備模式',
                                      '允许使用本地指令回退',
                                    ),
                                  ),
                                  value: p.getBool('voiceFallback') ?? true,
                                  onChanged: (v) =>
                                      savePreference('voiceFallback', v),
                                ),
                                const Divider(height: 24),
                                const SizedBox(height: 10),
                                DropdownButtonFormField<String>(
                                  initialValue:
                                      profileLanguages.contains(
                                        p.getString('voiceLanguage'),
                                      )
                                      ? p.getString('voiceLanguage')!
                                      : 'auto',
                                  isExpanded: true,
                                  decoration: InputDecoration(
                                    border: const OutlineInputBorder(),
                                    labelText: pick(
                                      'Speech & feedback language',
                                      '語音與播報語言',
                                      '语音与播报语言',
                                    ),
                                  ),
                                  items: [
                                    for (final tag in profileLanguages)
                                      DropdownMenuItem(
                                        value: tag,
                                        child: Text(
                                          languageDisplayName(tag, w),
                                        ),
                                      ),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) {
                                      savePreference('voiceLanguage', v);
                                    }
                                  },
                                ),
                                const SizedBox(height: 10),
                                DropdownButtonFormField<String>(
                                  initialValue:
                                      presets.any(
                                        (t) => t.id == selectedTone.id,
                                      )
                                      ? selectedTone.id
                                      : presets.first.id,
                                  isExpanded: true,
                                  decoration: InputDecoration(
                                    border: const OutlineInputBorder(),
                                    labelText: pick(
                                      'Voice tone preset',
                                      '音色方案',
                                      '音色方案',
                                    ),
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
                                  onChanged: (id) async {
                                    final chosen = findTonePreset(id);
                                    if (chosen != null) {
                                      await applySpokenTonePreset(chosen);
                                    }
                                  },
                                ),
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    OutlinedButton.icon(
                                      icon: const Icon(
                                        Icons.volume_up_outlined,
                                      ),
                                      label: Text(
                                        pick('Preview voice', '試聽語音', '试听语音'),
                                      ),
                                      onPressed: () => previewVoiceSample(
                                        context,
                                        language: spokenLanguage,
                                        voiceName: activeVoiceName,
                                        pitch: activePitch,
                                        rate: activeRate,
                                      ),
                                    ),
                                    TextButton.icon(
                                      icon: const Icon(Icons.tune),
                                      label: Text(
                                        pick(
                                          'New Custom Tone',
                                          '新建自訂音色',
                                          '新建自定义音色',
                                        ),
                                      ),
                                      onPressed: () async {
                                        final created =
                                            await showVoiceToneEditor(
                                              context,
                                              voices: voices,
                                              previewLanguage: spokenLanguage,
                                            );
                                        if (created != null) {
                                          await applySpokenTonePreset(created);
                                        }
                                      },
                                    ),
                                    if (!selectedTone.builtIn)
                                      IconButton(
                                        tooltip: pick('Delete', '刪除', '删除'),
                                        icon: const Icon(Icons.delete_outline),
                                        onPressed: () => deleteCustomTonePreset(
                                          selectedTone.id,
                                        ),
                                      ),
                                  ],
                                ),
                                if (widget.simulateVoice != null) ...[
                                  const SizedBox(height: 8),
                                  FilledButton.tonalIcon(
                                    onPressed: commandsOn
                                        ? widget.simulateVoice
                                        : null,
                                    icon: const Icon(Icons.keyboard),
                                    label: Text(
                                      pick(
                                        'Simulate Voice Command',
                                        '模擬語音指令',
                                        '模拟语音指令',
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        if (widget.openVoiceAssistant != null) ...[
                          const SizedBox(height: 12),
                          Card(
                            clipBehavior: Clip.antiAlias,
                            child: ListTile(
                              minVerticalPadding: 14,
                              leading: IconBadge(
                                SettingsSection.voiceAssistant.icon,
                                Color(SettingsSection.voiceAssistant.tint),
                              ),
                              title: Text(
                                SettingsSection.voiceAssistant.title(w),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                aiOn
                                    ? pick(
                                        'External LLM On · ${profiles.length} saved',
                                        '外部 LLM 已開啟 · 已儲存 ${profiles.length} 個助手',
                                        '外部 LLM 已开启 · 已保存 ${profiles.length} 个助手',
                                      )
                                    : pick(
                                        'External LLM Off · Optional companion chat',
                                        '外部 LLM 已關閉 · 可選聊天功能',
                                        '外部 LLM 已关闭 · 可选聊天功能',
                                      ),
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: widget.openVoiceAssistant,
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Card(
                          clipBehavior: Clip.antiAlias,
                          child: ExpansionTile(
                            title: Text(
                              pick('Advanced Settings', '進階設定', '高级设置'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              pick(
                                'Hands-free listening on Home screen & safeguards',
                                '主畫面免點擊持續聆聽與用量保護',
                                '主屏免点击持续聆听与用量保护',
                              ),
                            ),
                            childrenPadding: const EdgeInsets.fromLTRB(
                              16,
                              0,
                              16,
                              16,
                            ),
                            children: [
                              Card(
                                color: Theme.of(
                                  context,
                                ).colorScheme.errorContainer,
                                child: ListTile(
                                  leading: const Icon(
                                    Icons.warning_amber_rounded,
                                  ),
                                  title: Text(
                                    pick(
                                      'Hands-free listening stays active on the Home screen and restarts after each reply. If an external AI assistant is selected without a wake phrase, TV or nearby conversations may be sent to your provider and consume API tokens quickly. Continuous listening also increases battery use.',
                                      '開啟免點擊持續聆聽後，停留在主畫面時麥克風會自動保持聆聽。若選擇了外部 AI 助手且關閉喚醒詞，電視或旁人談話可能會送往外部介面並快速消耗 Token 用量。持續聆聽亦會增加耗電。',
                                      '开启免点击持续聆听后，停留在主屏时麦克风会自动保持聆听。若选择了外部 AI 助手且关闭唤醒词，电视或旁人谈话可能会发送给外部接口并快速消耗 Token 用量。持续聆听也会增加耗电。',
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  pick(
                                    'Hands-free always-listening (Home screen)',
                                    '免點擊持續聆聽（主畫面自動生效）',
                                    '免点击持续聆听（主屏自动生效）',
                                  ),
                                ),
                                subtitle: Text(
                                  pick(
                                    'Speak directly on the Home screen without tapping a button.',
                                    '開啟後回到主畫面即可直接說話，無需先按語音鍵。',
                                    '开启后回到主屏即可直接说话，无需先按语音键。',
                                  ),
                                ),
                                value: alwaysListen,
                                onChanged: (v) async {
                                  await savePreference('voiceAlwaysListen', v);
                                  if (v && !commandsOn) {
                                    await savePreference(
                                      'voiceAssistant',
                                      true,
                                    );
                                  }
                                },
                              ),
                              const SizedBox(height: 10),
                              DropdownButtonFormField<String>(
                                initialValue: alwaysProfileId,
                                isExpanded: true,
                                decoration: InputDecoration(
                                  border: const OutlineInputBorder(),
                                  labelText: pick(
                                    'Always-listening handler',
                                    '持續聆聽處理方式',
                                    '持续聆听处理方式',
                                  ),
                                ),
                                items: [
                                  DropdownMenuItem(
                                    value: '',
                                    child: Text(
                                      pick(
                                        'Local commands only (0 Token)',
                                        '僅本機指令（不消耗 Token）',
                                        '仅本地指令（不消耗 Token）',
                                      ),
                                    ),
                                  ),
                                  for (final v in profiles)
                                    DropdownMenuItem(
                                      value: v.id,
                                      child: Text(
                                        '${v.name} (${pick('AI Assistant', 'AI 助手', 'AI 助手')})',
                                      ),
                                    ),
                                ],
                                onChanged: (v) {
                                  if (v != null) {
                                    savePreference(
                                      'voiceAlwaysListenProfileId',
                                      v,
                                    );
                                  }
                                },
                              ),
                              const SizedBox(height: 8),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  pick('Require wake phrase', '需要喚醒詞', '需要唤醒词'),
                                ),
                                subtitle: Text(
                                  pick(
                                    'Ignore background chatter that does not mention the wake phrase.',
                                    '自動忽略未提及喚醒詞的背景對話，避免誤觸與浪費 Token。',
                                    '自动忽略未提及唤醒词的背景对话，避免误触与浪费 Token。',
                                  ),
                                ),
                                value: wakeEnabled,
                                onChanged: (v) =>
                                    savePreference('voiceWakeWordEnabled', v),
                              ),
                              if (wakeEnabled) ...[
                                const SizedBox(height: 6),
                                TextFormField(
                                  controller: wakeController,
                                  focusNode: wakeFocus,
                                  minLines: 1,
                                  maxLines: 3,
                                  textInputAction: TextInputAction.done,
                                  decoration: InputDecoration(
                                    border: const OutlineInputBorder(),
                                    labelText: pick(
                                      'Wake phrases (separate with /)',
                                      '喚醒詞（可用 / 分隔多個）',
                                      '唤醒词（可用 / 分隔多个）',
                                    ),
                                    helperText: pick(
                                      'e.g. Assistant / TapCall — auto-formatted',
                                      '例如：助手 / 小幫手（自動整理格式）',
                                      '例如：助手 / 小帮手（自动整理格式）',
                                    ),
                                  ),
                                  onFieldSubmitted: (_) => normalizeWakeText(),
                                  onChanged: (_) => wakeEdited = true,
                                ),
                                ValueListenableBuilder<TextEditingValue>(
                                  valueListenable: wakeController,
                                  builder: (_, value, _) => Wrap(
                                    spacing: 6,
                                    children: [
                                      for (final phrase in parseWakePhrases(
                                        value.text,
                                      ))
                                        Chip(
                                          visualDensity: VisualDensity.compact,
                                          label: Text(phrase),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                              const Divider(height: 24),
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                dense: true,
                                title: Text(
                                  pick(
                                    'System speech recognition',
                                    '系統語音辨識',
                                    '系统语音识别',
                                  ),
                                ),
                                trailing: Text(
                                  speechStatus == null
                                      ? pick('Not reported', '未有資料', '未报告')
                                      : speechStatus?['available'] == true
                                      ? pick('Available', '可用', '可用')
                                      : pick('Unavailable', '無法使用', '不可用'),
                                ),
                              ),
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                dense: true,
                                title: Text(
                                  pick(
                                    'On-device recognition',
                                    '裝置端辨識',
                                    '设备端识别',
                                  ),
                                ),
                                trailing: Text(
                                  speechStatus?['onDeviceAvailable'] == true
                                      ? pick('Supported', '支援', '支持')
                                      : pick('Not reported', '未有資料', '未报告'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
              if (widget.section == SettingsSection.sos) ...[
                strings(pick('SOS contact', '緊急聯絡人', '紧急联系人'), 'sos', {
                  '': pick('Choose a person', '選擇聯絡人', '选择联系人'),
                  ...widget.people,
                }),
                CheckboxListTile(
                  title: Text(pick('SMS', '簡訊', '短信')),
                  subtitle: Text(
                    pick(
                      'Send by SMS to the SOS contact. Carrier charges may apply.',
                      '傳送至緊急聯絡人，電訊商可能收費。',
                      '发送至紧急联系人，运营商可能收费。',
                    ),
                  ),
                  value: p.getBool('smsEnabled') ?? false,
                  onChanged: requestingSms ? null : (v) => enableSms(v == true),
                ),
                ListTile(
                  title: Text(pick('Edit SOS message', '編輯緊急訊息', '编辑紧急消息')),
                  subtitle: Text(
                    p.getString('smsMessage') ?? w.defaultSosMessage,
                  ),
                  onTap: editSms,
                ),
                CheckboxListTile(
                  title: Text(
                    pick(
                      'Include phone location coordinates',
                      '附帶手機位置座標',
                      '附带手机位置坐标',
                    ),
                  ),
                  subtitle: Text(
                    pick(
                      'Add available coordinates to messages and SOS history.',
                      '在訊息及 SOS 紀錄附上可用座標。',
                      '在消息和 SOS 记录中附上可用坐标。',
                    ),
                  ),
                  value: p.getBool('sosLocation') ?? false,
                  onChanged: (v) async {
                    if (v == true) {
                      try {
                        if (await deviceTools.invokeMethod<bool>(
                              'allowLocation',
                            ) !=
                            true) {
                          if (mounted) {
                            widget.onError(
                              pick(
                                'Enable Location in Permissions.',
                                '請在權限管理啟用位置。',
                                '请在权限管理中启用位置。',
                              ),
                            );
                          }
                          return;
                        }
                      } on PlatformException {
                        if (mounted) widget.onError(w.error);
                        return;
                      }
                    }
                    await savePreference('sosLocation', v == true);
                  },
                ),
                const SosLogView(),
              ],
              if (widget.section == SettingsSection.weather) ...[
                SwitchListTile(
                  title: Text(
                    pick(
                      'Use phone location for weather',
                      '使用手機位置取得天氣',
                      '使用手机位置获取天气',
                    ),
                  ),
                  subtitle: Text(
                    pick(
                      'Share an approximate location with Open-Meteo when Weather is pressed. Otherwise use Hong Kong Observatory.',
                      '按天氣時向 Open-Meteo 提供大約位置。關閉時使用香港天文台。',
                      '按天气时向 Open-Meteo 提供大致位置。关闭时使用香港天文台。',
                    ),
                  ),
                  value: p.getBool('localWeather') ?? false,
                  onChanged: (v) => savePreference('localWeather', v),
                ),
              ],
              if (widget.section == SettingsSection.board) ...[
                widget.boardControl,
                ListTile(
                  leading: const Icon(Icons.verified_user_outlined),
                  title: Text(pick('Permissions', '權限管理', '权限管理')),
                  subtitle: Text(
                    pick(
                      'Manage Bluetooth and optional call-control accessibility permissions',
                      '管理藍牙與可選通話控制無障礙權限',
                      '管理蓝牙与可选通话控制无障碍权限',
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const PermissionsPage(),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _SmsEditor extends StatefulWidget {
  const _SmsEditor({required this.initial});
  final String initial;
  @override
  State<_SmsEditor> createState() => _SmsEditorState();
}

class _SmsEditorState extends State<_SmsEditor> {
  late final controller = TextEditingController(text: widget.initial);
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext ctx) {
    final w = Words(ctx);
    return AlertDialog(
      scrollable: true,
      title: Text(w.pick('SOS text message', '緊急短訊', '紧急短信')),
      content: TextFormField(
        controller: controller,
        minLines: 2,
        maxLines: 5,
        maxLength: 250,
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(w.cancel)),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (_, value, _) => FilledButton(
            onPressed:
                value.text.trim().isEmpty || value.text.trim().length > 500
                ? null
                : () => Navigator.pop(ctx, value.text.trim()),
            child: Text(w.save),
          ),
        ),
      ],
    );
  }
}
