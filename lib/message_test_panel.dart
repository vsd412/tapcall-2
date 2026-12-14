import 'package:flutter/foundation.dart';
import 'dart:async';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'camera_link.dart';
import 'words.dart';

class MessageTestPanel extends StatefulWidget {
  const MessageTestPanel({super.key, required this.link});
  final CameraLink link;
  @override
  State<MessageTestPanel> createState() => _MessageTestPanelState();
}

class _MessageTestPanelState extends State<MessageTestPanel> {
  static const device = MethodChannel('tapcall/device');
  Map<Object?, Object?> report = {};
  bool busy = false;
  Timer? refresh;
  bool get pending => report.containsValue('pending');

  @override
  void initState() {
    super.initState();
    poll();
  }

  @override
  void dispose() {
    refresh?.cancel();
    super.dispose();
  }

  Future<void> poll() async {
    refresh?.cancel();
    try {
      final result = await device.invokeMapMethod<Object?, Object?>(
        'messageTestStatus',
      );
      if (!mounted || result == null) return;
      if (!mapEquals(result, report)) setState(() => report = result);
      if (pending || report['sms'] == 'submitted') {
        refresh = Timer(Duration(seconds: pending ? 1 : 8), poll);
      }
    } on PlatformException {
      // Reopen this panel to refresh after an interrupted activity.
    } on MissingPluginException {
      return;
    }
  }

  Future<void> send() async {
    final number = widget.link.recipient, w = Words(context);
    if (busy || pending || number.isEmpty) return;
    setState(() => busy = true);
    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(
            w.pick('Send two test messages?', '傳送兩則測試訊息？', '发送两条测试消息？'),
          ),
          content: Text(
            '+$number\n\n${w.pick("One SMS and one MMS with a 3-second animation. No camera footage, location or SOS call. Charges may apply.", "各傳一則短訊和附有 3 秒動畫的多媒體訊息。沒有相機畫面或位置，不會撥號。可能收費。", "各发一条短信和附带 3 秒动画的彩信。不含相机画面或位置，不会拨号。可能收费。")}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(w.pick('Cancel', '取消', '取消')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(w.pick('Send once', '傳送一次', '发送一次')),
            ),
          ],
        ),
      );
      if (!mounted || ok != true) return;
      if (await device.invokeMethod<bool>('allowSms') != true ||
          !mounted ||
          number != widget.link.recipient ||
          await device.invokeMethod<bool>('messageTestSend', {
                'number': number,
                'locale': w.pick('en', 'zh-Hant', 'zh'),
              }) !=
              true) {
        throw StateError('check');
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              w.pick(
                'Check permission and number. Wait at least 30 seconds between tests.',
                '請檢查權限和號碼。兩次測試至少相隔 30 秒。',
                '请检查权限和号码。两次测试至少间隔 30 秒。',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
        await poll();
      }
    }
  }

  Widget row(String key, Words w) {
    final value = report[key];
    final name = key == 'sms'
        ? w.pick('SMS', '短訊', '短信')
        : w.pick('Video MMS', '影片多媒體訊息', '视频彩信');
    final state = switch (value) {
      'pending' => w.pick('Awaiting result', '等候回覆', '等待回复'),
      'delivered' => w.pick('Delivery reported', '收到送達報告', '收到送达报告'),
      'undelivered' => w.pick('Not delivered', '未送達', '未送达'),
      'submitted' => w.pick(
        'Submitted · receipt unknown',
        '已提交，未確認送達',
        '已提交，未确认送达',
      ),
      'accepted' => w.pick(
        'Carrier accepted · receipt unknown',
        '電訊商已接受，未確認送達',
        '运营商已接受，未确认送达',
      ),
      'rejected' when report['mms.response'] == 225 => w.pick(
        'MMS service denied',
        '電訊商拒絕多媒體服務',
        '运营商拒绝彩信服务',
      ),
      'rejected' => w.pick('Carrier rejected', '電訊商拒絕', '运营商拒绝'),
      'credit' => w.pick('Insufficient credit', '餘額不足', '余额不足'),
      'permission' => w.pick('Permission missing', '缺少權限', '缺少权限'),
      'size' => w.pick('Over size limit', '超出大小限制', '超出大小限制'),
      'carrier' => w.pick(
        'Check SIM and MMS service',
        '檢查 SIM 卡及多媒體服務',
        '检查 SIM 卡和彩信服务',
      ),
      'failed' when key == 'sms' && report['sms.resultCode'] == 112 => w.pick(
        'Network error',
        '網絡錯誤',
        '网络错误',
      ),
      'failed' => w.pick('Failed', '傳送失敗', '发送失败'),
      _ => w.pick('Unknown · no retry', '結果不明，不會重試', '结果不明，不会重试'),
    };
    final details = [
      for (final field in ['resultCode', 'response', 'http', 'radio'])
        if (report['$key.$field'] != null &&
            (field != 'radio' || report['$key.$field'] != 0))
          '${const {'resultCode': 'Android', 'response': 'MMS', 'http': 'HTTP', 'radio': 'RIL'}[field]} ${report['$key.$field']}',
    ];
    final failed = [
      'undelivered',
      'rejected',
      'failed',
      'credit',
      'size',
      'carrier',
      'permission',
    ].contains(value);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        failed ? Icons.error_outline : Icons.info_outline,
        color: failed ? Theme.of(context).colorScheme.error : null,
      ),
      title: Text('$name · $state'),
      subtitle: details.isEmpty ? null : Text(details.join(' · ')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = Words(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          onPressed: busy || pending || widget.link.recipient.isEmpty
              ? null
              : send,
          icon: const Icon(Icons.send_outlined),
          label: Text(
            w.pick('Test SMS and sample video', '測試短訊和示範影片', '测试短信和示例视频'),
          ),
        ),
        if (report['time'] case final int time) ...[
          Text(
            '${w.pick("Last test", "上次測試", "上次测试")} · ${DateTime.fromMillisecondsSinceEpoch(time).toString().split(".").first}',
          ),
          row('sms', w),
          row('mms', w),
        ],
      ],
    );
  }
}
