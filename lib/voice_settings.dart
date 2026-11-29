import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'ai_voice.dart';
import 'preferences.dart';
import 'words.dart';

Map<String, dynamic> get voiceConnection =>
    jsonDecode(preferences.value?.getString('voiceConnection') ?? '{}')
        as Map<String, dynamic>;

class VoiceSettings extends StatefulWidget {
  const VoiceSettings({super.key, required this.simulate});
  final VoidCallback simulate;
  @override
  State<VoiceSettings> createState() => _VoiceSettingsState();
}

class _VoiceSettingsState extends State<VoiceSettings> {
  late final keyField = TextEditingController(
    text: voiceConnection['key'] ?? '',
  );
  late final url = TextEditingController(
    text: voiceConnection['url'] ?? defaultVoiceUrl,
  );
  late final model = TextEditingController(
    text: voiceConnection['model'] ?? defaultVoiceModel,
  );
  final form = GlobalKey<FormState>();
  @override
  void dispose() {
    keyField.dispose();
    url.dispose();
    model.dispose();
    super.dispose();
  }

  Future<void> store(String key, Object value) async {
    try {
      await savePreference(key, value);
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(Words(context).error)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = Words(context), p = preferences.value!;
    final enabled = p.getBool('voiceAssistant') ?? false;
    return Form(
      key: form,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SwitchListTile(
            title: Text(w.pick('Enable voice assistant', '啟用語音助手', '启用语音助手')),
            value: enabled,
            onChanged: (v) => store('voiceAssistant', v),
          ),
          TextFormField(
            controller: keyField,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'DeepSeek API Key'),
          ),
          TextFormField(
            controller: url,
            decoration: InputDecoration(
              labelText: w.pick(
                'API endpoint (HTTPS)',
                'API 網址 (HTTPS)',
                'API 地址 (HTTPS)',
              ),
            ),
            validator: (v) {
              final uri = Uri.tryParse(v?.trim() ?? '');
              return uri?.scheme == 'https' &&
                      uri!.host.isNotEmpty &&
                      uri.userInfo.isEmpty
                  ? null
                  : w.pick(
                      'Enter a full HTTPS URL.',
                      '請輸入完整 HTTPS 網址。',
                      '请输入完整 HTTPS 地址。',
                    );
            },
          ),
          TextFormField(
            controller: model,
            decoration: InputDecoration(labelText: w.pick('Model', '模型', '模型')),
            validator: (v) => v == null || v.trim().isEmpty
                ? w.pick('Enter a model name.', '請輸入模型名稱。', '请输入模型名称。')
                : null,
          ),
          TextButton(
            onPressed: () async {
              if (form.currentState!.validate()) {
                await store(
                  'voiceConnection',
                  jsonEncode({
                    'key': keyField.text.trim(),
                    'url': url.text.trim(),
                    'model': model.text.trim(),
                  }),
                );
                if (context.mounted) FocusScope.of(context).unfocus();
              }
            },
            child: Text(w.save),
          ),
          SwitchListTile(
            title: Text(w.pick('Allow offline fallback', '允許離線指令', '允许离线指令')),
            value: p.getBool('voiceFallback') ?? true,
            onChanged: (v) => store('voiceFallback', v),
          ),
          FilledButton.icon(
            onPressed: enabled ? widget.simulate : null,
            icon: const Icon(Icons.keyboard),
            label: Text(w.pick('Simulate Voice Command', '模擬語音指令', '模拟语音指令')),
          ),
        ],
      ),
    );
  }
}
