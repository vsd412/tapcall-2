import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'caregiver.dart' show deviceTools;
import 'words.dart';

class PermissionsPage extends StatefulWidget {
  const PermissionsPage({super.key});

  @override
  State<PermissionsPage> createState() => _PermissionsPageState();
}

class _PermissionsPageState extends State<PermissionsPage>
    with WidgetsBindingObserver {
  Map<String, bool> status = {};
  bool failed = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refresh();
  }

  Future<void> refresh() async {
    try {
      final result = await deviceTools.invokeMapMethod<String, bool>(
        'permissionStatus',
      );
      if (mounted) {
        setState(() {
          status = result ?? {};
          failed = result == null;
        });
      }
    } on PlatformException {
      if (mounted) setState(() => failed = true);
    } on MissingPluginException {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pick = Words(context).pick;
    Widget row(
      String key,
      String title,
      String purpose, {
      bool service = false,
    }) {
      final enabled = status[key];
      final label = failed
          ? pick('Unavailable', '無法讀取', '无法读取')
          : enabled == null
          ? '…'
          : enabled
          ? pick('Granted', '已授權', '已授权')
          : pick('Not granted', '未授權', '未授权');
      return ListTile(
        title: Text(title),
        subtitle: Text('$label · $purpose'),
        trailing: IconButton(
          tooltip: pick(
            'Open Android settings',
            '開啟 Android 設定',
            '打开 Android 设置',
          ),
          icon: const Icon(Icons.open_in_new),
          onPressed: () async {
            try {
              await deviceTools.invokeMethod(
                key == 'notifications'
                    ? 'allowNotifications'
                    : service
                    ? 'accessibility'
                    : 'appSettings',
              );
              if (key == 'notifications' && mounted) await refresh();
            } on PlatformException {
              if (context.mounted) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(Words(context).error)));
              }
            }
          },
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        row(
          'contacts',
          pick('Contacts', '聯絡人', '联系人'),
          pick(
            'Find saved contacts and WhatsApp video shortcuts.',
            '尋找已儲存的聯絡人及 WhatsApp 視像捷徑。',
            '查找已保存的联系人和 WhatsApp 视频快捷方式。',
          ),
        ),
        row(
          'phone',
          pick('Phone calls', '撥打電話', '拨打电话'),
          pick(
            'Android requires this for one-tap WhatsApp video calls.',
            'Android 需要此權限才能一鍵撥打 WhatsApp 視像通話。',
            'Android 需要此权限才能一键拨打 WhatsApp 视频通话。',
          ),
        ),
        row(
          'sms',
          pick('SMS', '簡訊', '短信'),
          pick('Send an optional SOS text.', '可傳送緊急簡訊。', '可发送紧急短信。'),
        ),
        row(
          'notifications',
          pick('Notifications', '通知', '通知'),
          pick('Post interactive watch alerts.', '發送互動手錶通知。', '发送交互手表通知。'),
        ),
        row(
          'location',
          pick('Location', '位置', '位置'),
          pick(
            'Include optional SOS coordinates or get local weather.',
            '可附帶 SOS 座標或取得當地天氣。',
            '可附带 SOS 坐标或获取本地天气。',
          ),
        ),
        row(
          'nearby',
          pick('Bluetooth / Nearby devices', '藍牙／附近裝置', '蓝牙／附近设备'),
          pick(
            'Connect to the Call Stand. Older Android phones use Location for scanning.',
            '連接通話底座。舊版 Android 需要位置權限以搜尋底座。',
            '连接通话底座。旧版 Android 需要位置权限以搜索底座。',
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            pick(
              'Accessibility services (optional)\nDialing works without Accessibility.',
              '無障礙服務（選用）\n撥號無需啟用無障礙服務。',
              '无障碍服务（可选）\n拨号无需启用无障碍服务。',
            ),
          ),
        ),
        row(
          'buttons',
          pick('Answer and end calls', '接聽和掛斷', '接听和挂断'),
          pick(
            'Use the physical buttons on the Call Stand.',
            '使用底座的實體按鍵。',
            '使用底座的实体按键。',
          ),
          service: true,
        ),
        row(
          'return',
          pick('Return after calls', '通話後返回', '通话后返回'),
          pick(
            'Return to TapCall automatically when a call ends.',
            '通話結束後自動返回 TapCall。',
            '通话结束后自动返回 TapCall。',
          ),
          service: true,
        ),
      ],
    );
  }
}
