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
      String action = 'appSettings',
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
              await deviceTools.invokeMethod(action);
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

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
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
          'microphone',
          pick('Microphone', '麥克風', '麦克风'),
          pick('Listen to voice commands.', '聆聽語音指令。', '听取语音指令。'),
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
              'Optional call services\nDialing works without these services.',
              '通話服務（選用）\n撥號無需啟用這些服務。',
              '通话服务（可选）\n拨号无需启用这些服务。',
            ),
          ),
        ),
        row(
          'callNotifications',
          pick(
            'Notification access (Incoming calls)',
            '通知使用權（來電控制）',
            '通知使用权（来电控制）',
          ),
          pick(
            'Answer or decline incoming WhatsApp calls with the Call Stand. Reads only WhatsApp call alerts.',
            '透過通話底座接聽或拒接 WhatsApp 來電。僅讀取 WhatsApp 來電通知。',
            '通过通话底座接听或拒接 WhatsApp 来电。仅读取 WhatsApp 来电通知。',
          ),
          action: 'notificationAccess',
        ),
        row(
          'buttons',
          pick('Answer and end calls', '接聽和掛斷', '接听和挂断'),
          pick(
            'Use the physical buttons on the Call Stand.',
            '使用底座的實體按鍵。',
            '使用底座的实体按键。',
          ),
          action: 'accessibility',
        ),
        row(
          'return',
          pick(
            'One-tap video confirm & return after calls',
            '一鍵視像確認與通話後返回',
            '一键视频确认与通话后返回',
          ),
          pick(
            'Automatically confirm WhatsApp video calls started in TapCall and return to TapCall when calls end.',
            '自動確認從 TapCall 發起的 WhatsApp 視像通話，通話結束後返回 TapCall。',
            '自动确认从 TapCall 发起的 WhatsApp 视频通话，通话结束后返回 TapCall。',
          ),
          action: 'accessibility',
        ),
      ],
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: Card(child: content),
    );
  }
}
