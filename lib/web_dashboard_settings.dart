import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'web_dashboard.dart';
import 'words.dart';

class WebDashboardSettings extends StatefulWidget {
  const WebDashboardSettings({
    super.key,
    required this.dashboard,
    required this.toggle,
    required this.preview,
  });
  final WebDashboard dashboard;
  final Future<void> Function(bool) toggle;
  final VoidCallback preview;

  @override
  State<WebDashboardSettings> createState() => _WebDashboardSettingsState();
}

class _WebDashboardSettingsState extends State<WebDashboardSettings> {
  bool busy = false;
  final customPin = TextEditingController();
  @override
  void dispose() {
    customPin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = Words(context),
        api = widget.dashboard.api,
        url = widget.dashboard.url;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SwitchListTile(
          title: Text(w.pick('Local Web Dashboard', '區域網路網頁控制台', '局域网网页控制台')),
          value: url != null,
          onChanged: busy
              ? null
              : (on) async {
                  setState(() => busy = true);
                  try {
                    await widget.toggle(on);
                  } on SocketException {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            w.pick(
                              'Connect to home Wi-Fi and check that port 8765 is available.',
                              '請連接家庭 Wi-Fi 並確認連接埠 8765 可用。',
                              '请连接家庭 Wi-Fi 并确认端口 8765 可用。',
                            ),
                          ),
                        ),
                      );
                    }
                  } finally {
                    if (mounted) setState(() => busy = false);
                  }
                },
        ),
        Text(
          w.pick(
            'Use only on trusted home Wi-Fi. HTTP is unencrypted. Turn off when finished.',
            '僅在信任的家庭 Wi-Fi 使用。HTTP 未加密，用完請關閉。',
            '仅在信任的家庭 Wi-Fi 使用。HTTP 未加密，用完请关闭。',
          ),
        ),
        if (url != null)
          ListTile(
            title: SelectableText(url),
            trailing: IconButton(
              tooltip: w.pick('Copy URL', '複製網址', '复制网址'),
              icon: const Icon(Icons.copy),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: url));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        w.pick('URL copied', '已複製網址', '已复制网址'),
                      ),
                    ),
                  );
                }
              },
            ),
          ),
        const SizedBox(height: 20),
        Text(
          'PIN　${api.pin}',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        Wrap(
          children: [
            TextButton(
              onPressed: () =>
                  setState(() => api.changePin(generateDashboardPin())),
              child: Text(w.pick('Regenerate PIN', '重新產生 PIN', '重新生成 PIN')),
            ),
          ],
        ),
        TextField(
          controller: customPin,
          keyboardType: TextInputType.number,
          obscureText: true,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(6),
          ],
          decoration: InputDecoration(
            labelText: w.pick(
              'Custom six-digit PIN',
              '自訂六位數 PIN',
              '自定义六位数 PIN',
            ),
          ),
        ),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: customPin,
          builder: (_, value, _) => TextButton(
            onPressed: value.text.length == 6
                ? () {
                    setState(() {
                      api.changePin(customPin.text);
                      customPin.clear();
                    });
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          w.pick('PIN updated', '已更新 PIN', '已更新 PIN'),
                        ),
                      ),
                    );
                  }
                : null,
            child: Text(w.pick('Set PIN', '設定 PIN', '设置 PIN')),
          ),
        ),
        const SizedBox(height: 16),
        OutlinedButton(
          onPressed: widget.preview,
          child: Text(w.pick('Test Incoming Notice', '測試接收留言', '测试接收留言')),
        ),
      ],
    );
  }
}
