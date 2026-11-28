import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'preferences.dart';
import 'words.dart';
import 'permissions.dart';
import 'settings_hub.dart';
import 'sos_log_view.dart';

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
    required this.onError,
  });
  final SettingsSection section;
  final Widget boardControl;
  final Map<String, String> people;
  final void Function(String) onError;
  @override
  State<CaregiverOptions> createState() => _Options();
}

class _Options extends State<CaregiverOptions> {
  Map<String, String> voices = {};
  bool requestingSms = false;

  Future<void> editSms() async {
    final w = Words(context);
    var draft =
        preferences.value?.getString('smsMessage') ?? w.defaultSosMessage;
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
    if (widget.section == SettingsSection.speech) loadVoices();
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
              if (widget.section == SettingsSection.speech) ...[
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
                    pick('WhatsApp message', 'WhatsApp 訊息', 'WhatsApp 消息'),
                  ),
                  subtitle: Text(
                    pick(
                      'Save a draft in SOS history. After the call, open it and tap Send in WhatsApp.',
                      '將草稿儲存在 SOS 紀錄。通話後開啟草稿，再於 WhatsApp 按傳送。',
                      '将草稿保存在 SOS 记录。通话后打开草稿，再在 WhatsApp 中点发送。',
                    ),
                  ),
                  value: p.getBool('whatsappSos') ?? false,
                  onChanged: (v) => savePreference('whatsappSos', v == true),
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
                  title: Text(
                    pick('Permissions', '權限管理', '权限管理'),
                  ),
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
