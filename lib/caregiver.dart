import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'preferences.dart';
import 'words.dart';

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
                    : CircularProgressIndicator(value: progress.value),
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
    required this.onError,
  });
  final Map<String, String> people;
  final void Function(String) onError;
  @override
  State<CaregiverOptions> createState() => _Options();
}

class _Options extends State<CaregiverOptions> {
  Map<String, String> voices = {};
  @override
  void initState() {
    super.initState();
    loadVoices();
  }

  Future<void> loadVoices() async {
    try {
      final result = await deviceTools.invokeMapMethod<String, String>(
        'voices',
      );
      if (mounted) setState(() => voices = result ?? {});
    } on PlatformException {
      if (mounted) widget.onError(Words(context).error);
    } on MissingPluginException {
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = Words(context), p = preferences.value!;
    final pick = w.pick;
    Widget choice(String title, String key, List<String> items) => ListTile(
      title: Text(title),
      subtitle: DropdownButton<int>(
        isExpanded: true,
        value: p.getInt(key) ?? 0,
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
          subtitle: DropdownButton<String>(
            isExpanded: true,
            value: options.containsKey(p.getString(key))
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
    return Column(
      children: [
        SwitchListTile(
          title: Text(pick('Elderly Lock', '長者鎖', '长者锁')),
          value: lock,
          onChanged: (v) => savePreference('lock', v),
        ),
        ListTile(
          title: Text(
            pick('Hold for $seconds seconds', '按住 $seconds 秒', '按住 $seconds 秒'),
          ),
          subtitle: Slider(
            min: 1,
            max: 5,
            divisions: 4,
            value: seconds.toDouble(),
            onChanged: lock ? (v) => savePreference('hold', v.round()) : null,
          ),
        ),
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
        SwitchListTile(
          title: Text(pick('Spoken feedback', '語音提示', '语音提示')),
          value: p.getBool('speech') ?? true,
          onChanged: (v) async {
            await savePreference('speech', v);
            if (!v) await deviceTools.invokeMethod('stop');
          },
        ),
        strings(pick('Offline voice', '離線語音', '离线语音'), 'voice', {
          '': pick('System default', '系統預設', '系统默认'),
          if ((p.getString('voice') ?? '').isNotEmpty &&
              !voices.containsKey(p.getString('voice')))
            p.getString('voice')!: pick(
              'Selected voice unavailable',
              '所選語音無法使用',
              '所选语音无法使用',
            ),
          ...voices,
        }),
        TextButton(
          onPressed: () async {
            try {
              await deviceTools.invokeMethod('preview', {
                'voice': p.getString('voice') ?? '',
              });
            } on PlatformException {
              if (context.mounted) {
                widget.onError(
                  pick(
                    'Install an offline voice in Android settings.',
                    '請在 Android 設定安裝離線語音。',
                    '请在 Android 设置安装离线语音。',
                  ),
                );
              }
            }
          },
          child: Text(pick('Preview voice', '試聽', '试听')),
        ),
        strings(pick('SOS contact', '緊急聯絡人', '紧急联系人'), 'sos', {
          '': pick('Choose a person', '選擇聯絡人', '选择联系人'),
          ...widget.people,
        }),
        SwitchListTile(
          title: Text(
            pick('Use phone location for weather', '使用手機位置取得天氣', '使用手机位置获取天气'),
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
        ListTile(
          title: Text(
            pick(
              'Automatic return and board call buttons',
              '通話後返回及控制板通話按鈕',
              '通话后返回及控制板通话按钮',
            ),
          ),
          subtitle: Text(
            pick(
              'Enable each service separately in Android Accessibility settings.',
              '請在 Android 無障礙設定分別啟用服務。',
              '请在 Android 无障碍设置分别启用服务。',
            ),
          ),
          onTap: () => deviceTools.invokeMethod('accessibility'),
        ),
      ],
    );
  }
}
