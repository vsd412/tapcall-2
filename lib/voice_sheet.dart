import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'ai_voice.dart';
import 'caregiver.dart' show deviceTools;
import 'contacts.dart';
import 'preferences.dart';
import 'voice_settings.dart';
import 'voice_profiles.dart';
import 'ui_sheets.dart';
import 'words.dart';

class VoiceSheet extends StatefulWidget {
  const VoiceSheet({
    super.key,
    required this.people,
    required this.speak,
    required this.weather,
    this.initialProfileId,
    this.keyboard = false,
    this.initialConfirmSos = false,
    this.engine = const AiVoiceEngine(),
  });
  final Iterable<Person> people;
  final Future<void> Function(
    String text, {
    String? language,
    String? voiceName,
    double? pitch,
    double? rate,
    SpeechCategory? category,
  })
  speak;
  final Future<String> Function(Words) weather;
  final String? initialProfileId;
  final bool keyboard;
  final bool initialConfirmSos;
  final AiVoiceEngine engine;
  @override
  State<VoiceSheet> createState() => _VoiceSheetState();
}

class _VoiceSheetState extends State<VoiceSheet> with WidgetsBindingObserver {
  final input = TextEditingController();
  late bool keyboard = widget.keyboard;
  bool busy = false, listening = false;
  late bool confirm = widget.initialConfirmSos;
  String transcript = '', reply = '', source = '';
  int generation = 0;
  late bool handsFree =
      !widget.keyboard &&
      preferences.value?.getBool('voiceAlwaysListen') == true;
  bool paused = false;
  Timer? restart;
  int errors = 0;
  late String? selected = widget.initialProfileId;
  VoiceProfile? get profile =>
      externalVoiceEnabled ? resolveProfile(voiceProfiles) : null;
  VoiceProfile? resolveProfile(List<VoiceProfile> profiles) {
    final id =
        selected ??
        preferences.value?.getString(
          handsFree ? 'voiceAlwaysListenProfileId' : 'voiceActiveProfileId',
        );
    return profiles.where((v) => v.id == id).firstOrNull ??
        (handsFree ? null : profiles.firstOrNull);
  }

  void schedule() {
    restart?.cancel();
    if (!handsFree || paused || keyboard || busy || confirm || !mounted) return;
    final id = generation;
    restart = Timer(const Duration(milliseconds: 1700), () async {
      if (!current(id)) return;
      try {
        final speaking = await deviceTools.invokeMethod<bool>('speaking');
        if (!current(id) || paused || keyboard || confirm) return;
        if (speaking == null) {
          pause();
          return;
        }
        if (speaking) {
          schedule();
          return;
        }
        await run(mic: true, automatic: true);
      } catch (_) {
        if (current(id)) pause();
      }
    });
  }

  void pause() {
    restart?.cancel();
    generation++;
    if (listening) unawaited(stopListening());
    setState(() {
      paused = true;
      busy = false;
      listening = false;
    });
  }

  bool current(int id) =>
      mounted && generation == id && ModalRoute.of(context)?.isCurrent == true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.initialConfirmSos) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final w = Words(context);
        final prompt = w.pick('Start SOS now?', '現在啟動 SOS 嗎？', '现在启动 SOS 吗？');
        setState(() => reply = prompt);
        unawaited(widget.speak(prompt, category: SpeechCategory.sos));
      });
    }
    migrateVoiceProfiles().then((_) {
      if (mounted) {
        setState(() {});
        schedule();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      pause();
      setState(() {
        busy = false;
        listening = false;
        confirm = false;
      });
    }
  }

  Future<void> stopListening() async {
    try {
      await deviceTools.invokeMethod('cancelListening');
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (listening) unawaited(stopListening());
    restart?.cancel();
    input.dispose();
    super.dispose();
  }

  late Words replyWords;

  Future<void> answer(
    String value, {
    SpeechCategory category = SpeechCategory.assistant,
  }) async {
    setState(() => reply = value);
    final speech = widget.speak(
      value,
      category: category,
      voiceName: profile?.voiceName,
      pitch: profile?.pitch,
      rate: profile?.rate,
      language: replyWords.pick('en-US', 'zh-HK', 'zh-CN'),
    );
    if (handsFree && !keyboard) await speech;
  }

  Future<void> run({bool mic = false, bool automatic = false}) async {
    if (busy || confirm) return;
    var text = input.text.trim();
    if (!mic && text.isEmpty) return;
    final id = ++generation;
    final app = Words(context);
    final language = resolveVoiceLanguage(profile?.language, app);
    var w = replyWords = voiceWords(language, mic ? '' : text, app);
    List<String>? candidates;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      listening = mic;
      reply = '';
      transcript = '';
      source = '';
    });
    try {
      if (mic) {
        if (!automatic) await deviceTools.invokeMethod('stop');
        if (!current(id)) return;
        final allowed = await deviceTools.invokeMethod<bool>('allowMicrophone');
        if (!current(id)) return;
        final response = allowed == true
            ? await deviceTools.invokeMapMethod<String, dynamic>('listen', {
                'language': w.pick('en-US', 'zh-HK', 'zh-CN'),
                'extended': false,
                'speed': voiceResponseSpeed,
              })
            : {'error': 'permission'};
        if (!current(id)) return;
        candidates = (response?['candidates'] as List?)
            ?.whereType<String>()
            .toList();
        text = (response?['text'] as String? ?? '').trim();
        if (text.isEmpty) {
          if (handsFree) {
            errors++;
            if (errors >= 3 ||
                [
                  'permission',
                  'unavailable',
                  'language_unavailable',
                  'network',
                ].contains(response?['error'])) {
              paused = true;
            }
          } else {
            setState(() => keyboard = true);
          }
          await answer(switch (response?['error']) {
            'network' => w.pick(
              'Check your network or type below.',
              '請檢查網絡或輸入指令。',
              '请检查网络或输入指令。',
            ),
            'language_unavailable' => w.pick(
              'Install speech support for this language or type below.',
              '請安裝此語言的語音套件或輸入指令。',
              '请安装此语言的语音包或输入指令。',
            ),
            'permission' => w.pick(
              'Allow microphone access in settings or type below.',
              '請在設定允許麥克風或輸入指令。',
              '请在设置允许麦克风或输入指令。',
            ),
            'unavailable' => w.pick(
              'Enable a system speech service or type below.',
              '請啟用系統語音服務或輸入指令。',
              '请启用系统语音服务或输入指令。',
            ),
            'audio' => w.pick(
              'Check your microphone and try again.',
              '請檢查麥克風再試。',
              '请检查麦克风再试。',
            ),
            'busy' => w.pick(
              'Speech recognition is busy. Try again shortly.',
              '語音服務忙碌，請稍後再試。',
              '语音服务忙，请稍后重试。',
            ),
            'no_match' => w.pick(
              'No speech understood. Speak again or type below.',
              '未能聽清楚，請再說一次或輸入。',
              '未听清楚，请再说一次或输入。',
            ),
            _ => w.pick(
              'Restart speech recognition or type below.',
              '請重新啟動語音辨識或輸入。',
              '请重新启动语音识别或输入。',
            ),
          });
          return;
        }
      }
      errors = 0;
      if (mic &&
          handsFree &&
          (preferences.value?.getBool('voiceWakeWordEnabled') ?? true)) {
        final command = filterWakePhrase(
          text,
          preferences.value?.getString('voiceWakeWord') ??
              app.pick('Assistant', '助手', '助手'),
          profile?.name ?? '',
          w,
        );
        if (command.isEmpty) {
          setState(
            () => reply = w.pick(
              'Waiting for wake phrase...',
              '等待喚醒詞…',
              '等待唤醒词…',
            ),
          );
          return;
        }
        text = command;
        candidates = [text];
      }
      setState(() {
        transcript = text;
        listening = false;
      });
      final active = profile;
      Future<String>? weather;
      Future<String> lookup(Words words) => weather ??= widget.weather(words);
      if (!mounted) return;
      final result = await widget.engine.interpretCandidates(
        candidates?.isNotEmpty == true ? candidates! : [text],
        app,
        currentTime: TimeOfDay.now().format(context),
        weatherLookup: lookup,
        people: widget.people,
        language: language,
        externalEnabled: externalVoiceEnabled && active != null,
        personality: active?.personality ?? '',
        reserveTurn: reserveVoiceTurn,
        privacyAccepted: voiceConnection['privacyAccepted'] == true,
        mode: active?.mode ?? VoiceEndpointMode.cloud,
        key: active?.key ?? '',
        url: active?.url ?? '',
        model: active?.model ?? '',
        fallback: preferences.value?.getBool('voiceFallback') ?? true,
      );
      if (!mounted || !current(id)) return;
      final intent = result.intent;
      w = replyWords = result.words;
      transcript = text = result.matchedText;
      setState(
        () => source = intent.online
            ? w.pick('External LLM', '外部 LLM', '外部 LLM')
            : w.pick('Local commands', '本機指令', '本地指令'),
      );
      switch (intent.action) {
        case VoiceAction.chat:
          await answer(intent.reply);
        case VoiceAction.tellTime:
          final time = TimeOfDay.now().format(context);
          await answer(
            intent.online
                ? intent.reply
                : w.pick(time, '依家係 $time', '现在是 $time'),
          );
        case VoiceAction.tellWeather:
          final value = intent.online ? intent.reply : await lookup(w);
          if (current(id)) await answer(value);
        case VoiceAction.callContact:
          final person = resolveSpokenContact(
            text,
            intent.contactName,
            widget.people,
          );
          if (person == null) {
            await answer(
              w.pick(
                'Please say the full name of one saved contact.',
                '請說出一位已儲存聯絡人的全名。',
                '请说出一位已保存联系人的全名。',
              ),
            );
          } else {
            Navigator.pop(context, (
              person: person,
              language: w.pick('en-US', 'zh-HK', 'zh-CN'),
            ));
          }
        case VoiceAction.triggerSos:
          setState(() => confirm = true);
          await answer(
            w.pick('Start SOS now?', '現在啟動 SOS 嗎？', '现在启动 SOS 吗？'),
            category: SpeechCategory.sos,
          );
      }
    } catch (_) {
      if (current(id)) {
        setState(() => keyboard = true);
        await answer(
          w.pick('Please try typing your command.', '請試試輸入指令。', '请试试输入指令。'),
        );
      }
    } finally {
      if (current(id)) {
        setState(() {
          busy = false;
          listening = false;
        });
        schedule();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = Words(context);
    final externalEnabled = externalVoiceEnabled;
    final profiles = voiceProfiles;
    final activeProfile = externalEnabled ? resolveProfile(profiles) : null;
    final status = listening
        ? w.pick('Listening…', '聆聽中…', '正在听…')
        : busy
        ? w.pick('Processing…', '處理中…', '处理中…')
        : w.pick('Tap to speak', '點按說話', '点按说话');
    return SafeArea(
      child: KeyboardInsetPadding(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      w.pick('AI Assistant', 'AI 助手', 'AI 助手'),
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  CloseButton(onPressed: () => Navigator.pop(context)),
                ],
              ),
              if (activeProfile case final active?)
                Chip(
                  avatar: VoiceProfileAvatar(active, size: 24),
                  label: Text(active.name),
                )
              else if (source.isEmpty)
                Text(w.pick('Local commands', '本機指令', '本地指令')),
              if (externalEnabled && profiles.length > 1)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final v in profiles)
                        ChoiceChip(
                          avatar: VoiceProfileAvatar(v, size: 24),
                          label: Text(v.name),
                          selected: v.id == activeProfile?.id,
                          onSelected: busy || confirm
                              ? null
                              : (_) async {
                                  setState(() => selected = v.id);
                                  await savePreference(
                                    'voiceActiveProfileId',
                                    v.id,
                                  );
                                },
                        ),
                    ],
                  ),
                ),
              if (handsFree && !keyboard) ...[
                if (!paused)
                  Text(w.pick('Hands-free active', '免點擊聆聽中', '免点击聆听中')),
                FilledButton.tonal(
                  onPressed: confirm
                      ? null
                      : () {
                          if (paused) {
                            setState(() {
                              paused = false;
                              errors = 0;
                            });
                            schedule();
                          } else {
                            pause();
                          }
                        },
                  child: Text(
                    paused
                        ? w.pick('Resume Listening', '繼續聆聽', '继续聆听')
                        : w.pick('Pause Listening', '暫停聆聽', '暂停聆听'),
                  ),
                ),
              ],
              if (activeProfile == null)
                VoiceLanguageChoices(
                  onChanged: busy || confirm
                      ? null
                      : (tag) async {
                          await savePreference('voiceLanguage', tag);
                          if (mounted) setState(() {});
                        },
                ),
              const SizedBox(height: 12),
              IconButton.filled(
                style: IconButton.styleFrom(
                  disabledForegroundColor: listening
                      ? Theme.of(context).colorScheme.onTertiaryContainer
                      : null,
                  fixedSize: const Size.square(88),
                  disabledBackgroundColor: listening
                      ? Theme.of(context).colorScheme.tertiaryContainer
                      : null,
                ),
                iconSize: 52,
                tooltip: status,
                onPressed:
                    busy || confirm || (handsFree && !paused && !keyboard)
                    ? null
                    : () => run(mic: true),
                icon: Icon(
                  listening ? Icons.graphic_eq_rounded : Icons.mic_rounded,
                ),
              ),
              const SizedBox(height: 12),
              if (!confirm)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    status,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
              if (source.isNotEmpty) ...[
                const SizedBox(height: 8),
                Chip(label: Text(source)),
              ],
              if (transcript.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        w.pick("You said: ", "你說：", "你说：") + transcript,
                      ),
                    ),
                  ),
                ),
              if (reply.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        reply,
                        style: Theme.of(context).textTheme.headlineSmall,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ),
              if (confirm)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Card(
                    color: Theme.of(context).colorScheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: OverflowBar(
                        alignment: MainAxisAlignment.center,
                        spacing: 12,
                        overflowSpacing: 12,
                        children: [
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(112, 56),
                            ),
                            onPressed: () async {
                              setState(() => confirm = false);
                              await answer(
                                replyWords.pick(
                                  'SOS canceled.',
                                  '已取消 SOS。',
                                  '已取消 SOS。',
                                ),
                              );
                              if (mounted) schedule();
                            },
                            child: Text(w.cancel),
                          ),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: Theme.of(
                                context,
                              ).colorScheme.error,
                              foregroundColor: Theme.of(
                                context,
                              ).colorScheme.onError,
                              minimumSize: const Size(112, 56),
                            ),
                            onPressed: () =>
                                Navigator.pop(context, Utility.sos),
                            child: Text(
                              w.pick('Start SOS', '啟動 SOS', '启动 SOS'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else if (keyboard) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: input,
                  enabled: !busy,
                  maxLength: 500,
                  decoration: InputDecoration(
                    labelText: w.pick('Type a command', '輸入指令', '输入指令'),
                  ),
                  onSubmitted: (_) => run(),
                ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: busy ? null : () => run(),
                  child: Text(w.pick('Run command', '執行指令', '执行指令')),
                ),
              ] else ...[
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: busy && !handsFree
                      ? null
                      : () {
                          pause();
                          setState(() {
                            keyboard = true;
                            handsFree = false;
                          });
                        },
                  icon: const Icon(Icons.keyboard),
                  label: Text(w.pick('Type a command', '輸入指令', '输入指令')),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
