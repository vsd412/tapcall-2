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
  String smsStatus = '';
  bool requestingSms = false;

  Future<void> refreshSmsStatus() async {
    try {
      final value = await deviceTools.invokeMethod<String>('smsStatus');
      if (mounted) setState(() => smsStatus = value ?? '');
    } on MissingPluginException {
      return;
    } on PlatformException {
      if (mounted) widget.onError(Words(context).error);
    }
  }

  Future<void> editSms() async {
    final w = Words(context);
    var draft =
        preferences.value?.getString('smsMessage') ??
        w.pick('I need help. Please call me.', '我需要幫助，請致電給我。', '我需要帮助，请给我打电话。');
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, change) => AlertDialog(
          scrollable: true,
          title: Text(w.pick('SOS text message', '緊急短訊', '紧急短信')),
          content: TextFormField(
            initialValue: draft,
            minLines: 2,
            maxLines: 5,
            maxLength: 250,
            onChanged: (v) => change(() => draft = v),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(w.cancel),
            ),
            FilledButton(
              onPressed: draft.trim().isEmpty || draft.trim().length > 500
                  ? null
                  : () => Navigator.pop(ctx, draft.trim()),
              child: Text(w.save),
            ),
          ],
        ),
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
      if ((preferences.value?.getString('smsMessage') ?? '').isEmpty)
        await editSms();
      if (!mounted ||
          (preferences.value?.getString('smsMessage') ?? '').isEmpty)
        return;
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
    loadVoices();
    refreshSmsStatus();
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
            pick('Also send an SOS text message', '同時傳送緊急短訊', '同时发送紧急短信'),
          ),
          subtitle: Text(
            pick(
              'Send by SMS to the SOS contact. Carrier charges may apply.',
              '傳送至緊急聯絡人，電訊商可能收費。',
              '发送至紧急联系人，运营商可能收费。',
            ),
          ),
          value: p.getBool('smsEnabled') ?? false,
          onChanged: requestingSms ? null : enableSms,
        ),
        ListTile(
          title: Text(pick('Edit SOS message', '編輯緊急短訊', '编辑紧急短信')),
          subtitle: Text(p.getString('smsMessage') ?? '—'),
          onTap: editSms,
        ),
        if (smsStatus.isNotEmpty)
          ListTile(
            title: Text(pick('Last SOS text message', '上次緊急短訊', '上次紧急短信')),
            subtitle: Text(switch (smsStatus) {
              'submitted' => pick(
                'Sent to carrier. Delivery unconfirmed.',
                '已交予電訊商，尚未確認送達。',
                '已提交运营商，尚未确认送达。',
              ),
              'failed' => pick(
                'Send failed. Check SMS permission, SIM and mobile service.',
                '傳送失敗，請檢查短訊權限、SIM 卡及網絡。',
                '发送失败，请检查短信权限、SIM 卡及网络。',
              ),
              _ => pick('Waiting for send result.', '等待傳送結果。', '等待发送结果。'),
            }),
            trailing: IconButton(
              tooltip: MaterialLocalizations.of(
                context,
              ).refreshIndicatorSemanticLabel,
              icon: const Icon(Icons.refresh),
              onPressed: refreshSmsStatus,
            ),
          ),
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
