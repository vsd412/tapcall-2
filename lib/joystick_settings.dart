import 'package:material_ui/material_ui.dart';
import 'preferences.dart';
import 'words.dart';

class JoystickSettings extends StatefulWidget {
  const JoystickSettings({super.key, required this.onError});
  final ValueChanged<String> onError;
  @override
  State<JoystickSettings> createState() => _JoystickSettingsState();
}

class _JoystickSettingsState extends State<JoystickSettings> {
  bool saving = false;

  Future<void> save(String key, bool value) async {
    setState(() => saving = true);
    try {
      await savePreference(key, value);
    } catch (_) {
      if (mounted) widget.onError(Words(context).error);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = Words(context), prefs = preferences.value!;
    final enabled = prefs.getBool('joystick') ?? false;
    Widget toggle(String key, String label, bool fallback) => SwitchListTile(
      title: Text(label),
      value: prefs.getBool(key) ?? fallback,
      onChanged: saving || (!enabled && key != 'joystick')
          ? null
          : (v) => save(key, v),
    );
    return ListView(
      children: [
        toggle(
          'joystick',
          w.pick('Enable joystick navigation', '啟用搖桿導航', '启用摇杆导航'),
          false,
        ),
        toggle(
          'joystickSpeech',
          w.pick('Speak focused button name', '讀出選中的按鍵名稱', '读出选中的按键名称'),
          true,
        ),
        toggle(
          'joystickSimulator',
          w.pick('Show virtual joystick on Home', '在主畫面顯示虛擬搖桿', '在主屏显示虚拟摇杆'),
          false,
        ),
      ],
    );
  }
}
