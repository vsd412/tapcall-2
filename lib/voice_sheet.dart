import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'ai_voice.dart';
import 'caregiver.dart' show deviceTools;
import 'contacts.dart';
import 'preferences.dart';
import 'voice_settings.dart';
import 'words.dart';

class VoiceSheet extends StatefulWidget {
  const VoiceSheet({
    super.key,
    required this.people,
    required this.speak,
    required this.weather,
    this.keyboard = false,
  });
  final Iterable<Person> people;
  final ValueChanged<String> speak;
  final Future<String> Function() weather;
  final bool keyboard;
  @override
  State<VoiceSheet> createState() => _VoiceSheetState();
}

class _VoiceSheetState extends State<VoiceSheet> with WidgetsBindingObserver {
  final input = TextEditingController();
  late bool keyboard = widget.keyboard;
  bool busy = false, listening = false, confirm = false;
  String transcript = '', reply = '', source = '';
  int generation = 0;
  bool current(int id) =>
      mounted && generation == id && ModalRoute.of(context)?.isCurrent == true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      generation++;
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
    input.dispose();
    super.dispose();
  }

  void answer(String value) {
    setState(() => reply = value);
    widget.speak(value);
  }

  Future<void> run({bool mic = false}) async {
    if (busy || confirm) return;
    var text = input.text.trim();
    if (!mic && text.isEmpty) return;
    final id = ++generation, w = Words(context);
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
        await deviceTools.invokeMethod('stop');
        if (!current(id)) return;
        final allowed = await deviceTools.invokeMethod<bool>('allowMicrophone');
        if (!current(id)) return;
        text = allowed == true
            ? (await deviceTools.invokeMethod<String>(
                        'listen',
                        w.pick('en-US', 'zh-HK', 'zh-CN'),
                      ) ??
                      '')
                  .trim()
            : '';
        if (!current(id)) return;
        if (text.isEmpty) {
          setState(() => keyboard = true);
          answer(
            w.pick(
              'Try the microphone again or type below.',
              '請再按麥克風，或在下方輸入。',
              '请再按麦克风，或在下方输入。',
            ),
          );
          return;
        }
      }
      setState(() {
        transcript = text;
        listening = false;
      });
      final config = voiceConnection;
      final intent = await const AiVoiceEngine().interpret(
        text,
        w,
        key: config['key'] ?? '',
        url: config['url'] ?? defaultVoiceUrl,
        model: config['model'] ?? defaultVoiceModel,
        fallback: preferences.value?.getBool('voiceFallback') ?? true,
      );
      if (!mounted || !current(id)) return;
      setState(
        () => source = intent.online
            ? w.pick('Online assistant', '線上助手', '在线助手')
            : preferences.value?.getBool('voiceFallback') != false
            ? w.pick('Offline commands', '離線指令', '离线指令')
            : '',
      );
      switch (intent.action) {
        case VoiceAction.chat:
          answer(intent.reply);
        case VoiceAction.tellTime:
          answer(TimeOfDay.now().format(context));
        case VoiceAction.tellWeather:
          final value = await widget.weather();
          if (current(id)) answer(value);
        case VoiceAction.callContact:
          final person = resolveSpokenContact(
            text,
            intent.contactName,
            widget.people,
          );
          if (person == null) {
            answer(
              w.pick(
                'Please say the full name of one saved contact.',
                '請說出一位已儲存聯絡人的全名。',
                '请说出一位已保存联系人的全名。',
              ),
            );
          } else {
            Navigator.pop(context, person);
          }
        case VoiceAction.triggerSos:
          setState(() => confirm = true);
          answer(w.pick('Start SOS now?', '現在啟動 SOS 嗎？', '现在启动 SOS 吗？'));
      }
    } catch (_) {
      if (current(id)) {
        setState(() => keyboard = true);
        answer(
          w.pick('Please try typing your command.', '請試試輸入指令。', '请试试输入指令。'),
        );
      }
    } finally {
      if (current(id)) {
        setState(() {
          busy = false;
          listening = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = Words(context);
    final status = listening
        ? w.pick('Listening…', '聆聽中…', '正在听…')
        : busy
        ? w.pick('Thinking…', '處理中…', '处理中…')
        : w.pick('Tap to speak', '點按說話', '点按说话');
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      w.pick('Voice Assistant', '語音助手', '语音助手'),
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  CloseButton(onPressed: () => Navigator.pop(context)),
                ],
              ),
              IconButton.filled(
                iconSize: 52,
                tooltip: status,
                onPressed: busy || confirm ? null : () => run(mic: true),
                icon: const Icon(Icons.mic_none_rounded),
              ),
              if (!confirm) Semantics(liveRegion: true, child: Text(status)),
              if (source.isNotEmpty) Text(source),
              if (transcript.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(transcript),
                ),
              if (reply.isNotEmpty)
                Text(
                  reply,
                  style: Theme.of(context).textTheme.headlineSmall,
                  textAlign: TextAlign.center,
                ),
              if (confirm)
                OverflowBar(
                  children: [
                    OutlinedButton(
                      onPressed: () {
                        setState(() => confirm = false);
                        answer(w.pick('SOS canceled.', '已取消 SOS。', '已取消 SOS。'));
                      },
                      child: Text(w.cancel),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(context, Utility.sos),
                      child: Text(w.pick('Start SOS', '啟動 SOS', '启动 SOS')),
                    ),
                  ],
                )
              else if (keyboard) ...[
                TextField(
                  controller: input,
                  enabled: !busy,
                  maxLength: 500,
                  decoration: InputDecoration(
                    labelText: w.pick('Type a command', '輸入指令', '输入指令'),
                  ),
                  onSubmitted: (_) => run(),
                ),
                FilledButton(
                  onPressed: busy ? null : () => run(),
                  child: Text(w.pick('Run command', '執行指令', '执行指令')),
                ),
              ] else
                TextButton.icon(
                  onPressed: busy
                      ? null
                      : () => setState(() => keyboard = true),
                  icon: const Icon(Icons.keyboard),
                  label: Text(w.pick('Type a command', '輸入指令', '输入指令')),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
