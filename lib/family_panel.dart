import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'family_session.dart';
import 'family_wifi.dart';
import 'preferences.dart';
import 'ui_sheets.dart';
import 'words.dart';

class FamilyPanel extends StatefulWidget {
  const FamilyPanel({super.key, this.protected = false});
  final bool protected;

  @override
  State<FamilyPanel> createState() => _FamilyPanelState();
}

class _FamilyPanelState extends State<FamilyPanel> {
  final code = TextEditingController(), draft = TextEditingController();

  @override
  void initState() {
    super.initState();
    family.addListener(_clearDraftOnDisconnect);
  }

  void _clearDraftOnDisconnect() {
    if (!family.connected && draft.text.isNotEmpty) draft.clear();
  }

  @override
  void dispose() {
    family.removeListener(_clearDraftOnDisconnect);
    code.dispose();
    draft.dispose();
    super.dispose();
  }

  Future<bool> confirm(String title, String action) async =>
      await showTapCallDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(Words(ctx).pick('Cancel', '取消', '取消')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> changeRole() async {
    final w = Words(context);
    final target = !caregiverMode;
    if (await confirm(
          target
              ? w.pick(
                  'Switch this phone to the caregiver dashboard?',
                  '將此手機切換到照護者主頁？',
                  '将此手机切换到照护者主页？',
                )
              : w.pick(
                  'Return to the senior home screen?',
                  '返回長者主畫面？',
                  '返回长者主屏？',
                ),
          w.pick('Switch', '切換', '切换'),
        ) &&
        mounted &&
        family.canSwitch &&
        !widget.protected) {
      family.wifiProblem = null;
      await savePreference('family.caregiver', target);
    }
  }

  Widget history(FamilyMessage m, Words w) {
    String at(String key) {
      final date = m.time(key);
      if (date == null) return '';
      final local = MaterialLocalizations.of(context);
      return '  ${local.formatShortDate(date)} ${local.formatTimeOfDay(TimeOfDay.fromDateTime(date))}';
    }

    final steps = {
      'sent': w.pick('Sent', '已送出', '已发送'),
      'received': w.pick('Received by phone', '手機已收到', '手机已收到'),
      'shown': w.pick('Displayed', '已顯示', '已显示'),
      'played': w.pick('Read aloud', '已朗讀', '已朗读'),
      'confirmed': w.pick('Confirmed', '已確認', '已确认'),
    };
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(m.text, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 10),
              if (m.pending)
                Text(w.pick('Queued for delivery', '等待傳送', '等待发送'))
              else
                for (final step in steps.entries)
                  if (m.has(step.key))
                    Text(
                      '${step.value}${at(step.key)}',
                      style: TextStyle(
                        height: 1.6,
                        color: step.key == 'confirmed' ? colors.primary : null,
                      ),
                    ),
              if (m.has('overdue') && !m.has('confirmed'))
                Text(
                  w.pick('Still awaiting confirmation', '仍未確認', '仍未确认'),
                  style: TextStyle(
                    color: colors.error,
                    fontWeight: FontWeight.bold,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: family,
    builder: (context, _) {
      final w = Words(context);
      final care = caregiverMode;
      final local = family.local;
      final problem = switch (family.wifiProblem) {
        WifiProblem.network => w.pick(
          'Connect to Wi-Fi or turn on a hotspot, then try again.',
          '請連接 Wi-Fi 或開啟熱點，然後重試。',
          '请连接 Wi-Fi 或开启热点，然后重试。',
        ),
        WifiProblem.invitation => w.pick(
          'Check the code and Wi-Fi. If this network blocks other devices, try a phone hotspot.',
          '請檢查邀請碼和 Wi-Fi。若網絡禁止裝置互連，請改用手機熱點。',
          '请检查邀请码和 Wi-Fi。若网络禁止设备互连，请改用手机热点。',
        ),
        WifiProblem.expired => w.pick(
          'Invitation expired. Create a new code.',
          '邀請已過期，請產生新邀請碼。',
          '邀请已过期，请生成新邀请码。',
        ),
        WifiProblem.disconnected => w.pick(
          'Wi-Fi session ended. Pair again to exchange messages.',
          'Wi-Fi 連線已結束，請重新配對以收發留言。',
          'Wi-Fi 连接已结束，请重新配对以收发留言。',
        ),
        null => null,
      };
      final link = family.link;
      final language = w.pick('en', 'zh-Hant', 'zh-Hans');
      final colors = Theme.of(context).colorScheme;
      final cancel = family.connected
          ? w.pick('Unpair', '解除配對', '解除配对')
          : w.pick('Cancel invitation', '取消邀請', '取消邀请');
      final controls = <Widget>[
        Text(
          care
              ? w.pick('Family messages', '家人留言', '家人留言')
              : w.pick('Senior mode', '長者模式', '长者模式'),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        if (local)
          Row(
            children: [
              Icon(Icons.wifi, color: colors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  w.pick('Local Wi-Fi', '本地 Wi-Fi', '本地 Wi-Fi'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
        if (link.isEmpty) ...[
          Text(
            local
                ? w.pick(
                    'Use the same Wi-Fi or phone hotspot. Keep both apps open. Messages clear when the session ends.',
                    '兩部手機請連接同一 Wi-Fi 或手機熱點，並保持應用程式開啟。連線結束後會清除留言。',
                    '两部手机请连接同一 Wi-Fi 或手机热点，并保持应用开启。连接结束后会清除留言。',
                  )
                : w.pick(
                    'Pair two phones over the internet. Only messages and their receipts are shared.',
                    '兩部手機可透過互聯網配對。只分享留言及回執。',
                    '两部手机可通过互联网配对。只分享留言和回执。',
                  ),
          ),
          if (widget.protected)
            Text(
              w.pick(
                'Turn off active check-ins, medication reminders and fall monitoring before changing roles.',
                '切換角色前，請先關閉已啟用的簽到、服藥提醒和跌倒偵測。',
                '切换角色前，请先关闭已启用的签到、用药提醒和摔倒检测。',
              ),
            ),
          OutlinedButton.icon(
            icon: const Icon(Icons.swap_horiz),
            onPressed: widget.protected || !family.canSwitch
                ? null
                : changeRole,
            label: Text(
              care
                  ? w.pick('Switch to senior mode', '切換至長者模式', '切换至长者模式')
                  : w.pick(
                      'Use this phone as caregiver',
                      '此手機用作照護者端',
                      '此手机用作照护者端',
                    ),
            ),
          ),
        ],
        if (familyTest)
          Text(
            w.pick(
              'USB test · Push notifications off',
              'USB 測試 · 推送通知已關閉',
              'USB 测试 · 推送通知已关闭',
            ),
          ),
        if (local && problem != null)
          Text(problem, style: TextStyle(color: colors.error)),
        if (family.unavailable)
          Text(
            w.pick(
              'Cloud service is not configured in this build.',
              '此版本尚未設定雲端服務。',
              '此版本尚未配置云服务。',
            ),
          ),
        if (family.failed)
          Text(
            w.pick(
              'Unable to sync. Check your connection and pairing code.',
              '同步失敗，請檢查網絡和配對碼。',
              '同步失败，请检查网络和配对码。',
            ),
            style: TextStyle(color: colors.error),
          ),
        if (family.cached)
          Text(
            w.pick(
              'Showing saved data. Changes will sync when online.',
              '目前顯示已儲存資料，連線後會自動同步。',
              '当前显示已保存数据，联网后会自动同步。',
            ),
          ),
        if (family.busy)
          const LinearProgressIndicator()
        else if (!local &&
            (!family.ready ||
                family.failed ||
                (!familyTest && !family.pushReady)))
          OutlinedButton(
            onPressed: () => family.start(language),
            child: Text(
              family.ready && !familyTest
                  ? w.pick(
                      'Reconnect and enable notifications',
                      '重新連線並啟用通知',
                      '重新连接并启用通知',
                    )
                  : w.pick('Connect to family service', '連接家人服務', '连接家人服务'),
            ),
          ),
        if ((local || family.ready) && !family.busy && link.isEmpty)
          if (!care)
            FilledButton(
              onPressed: () => family.action('invite'),
              child: Text(w.pick('Create invitation', '產生邀請碼', '生成邀请码')),
            )
          else ...[
            TextField(
              controller: code,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              maxLength: 12,
              decoration: InputDecoration(
                labelText: w.pick('12-digit invitation', '12 位邀請碼', '12 位邀请码'),
              ),
            ),
            FilledButton(
              onPressed: () async {
                await family.action('claim', code: code.text.trim());
                if (mounted && family.link.isNotEmpty) code.clear();
              },
              child: Text(w.pick('Request pairing', '申請配對', '申请配对')),
            ),
          ],
        if (!familyTest && family.cloudAvailable && family.canSwitch)
          TextButton(
            onPressed: () {
              code.clear();
              family.switchTransport();
            },
            child: Text(
              local
                  ? w.pick('Use cloud service', '使用雲端服務', '使用云服务')
                  : w.pick('Use local Wi-Fi', '使用本地 Wi-Fi', '使用本地 Wi-Fi'),
            ),
          ),
        if (link.isNotEmpty) ...[
          if (family.expired)
            Text(
              w.pick(
                'Invitation expired. Cancel to start again.',
                '邀請已過期，請取消後重試。',
                '邀请已过期，请取消后重试。',
              ),
            )
          else if (family.connected) ...[
            Row(
              children: [
                Icon(Icons.link, color: colors.primary),
                const SizedBox(width: 8),
                Text(w.pick('Paired', '已配對', '已配对')),
              ],
            ),
            if (local)
              Text(
                care
                    ? w.pick(
                        'Keep both apps open. Messages clear when disconnected.',
                        '請保持兩部手機的應用程式開啟。中斷連線後會清除留言。',
                        '请保持两部手机的应用开启。断开连接后会清除留言。',
                      )
                    : w.pick(
                        'Return to the senior home screen to see messages. Keep TapCall open.',
                        '請返回長者主畫面查看留言，並保持 TapCall 開啟。',
                        '请返回长者主屏查看留言，并保持 TapCall 开启。',
                      ),
              ),
            if (care) ...[
              TextField(
                controller: draft,
                minLines: 2,
                maxLines: 5,
                maxLength: 500,
                decoration: InputDecoration(
                  labelText: w.pick('Write a message', '寫留言', '写留言'),
                ),
              ),
              if (family.queueFull)
                Text(
                  w.pick(
                    'Wait for the senior to confirm earlier messages.',
                    '請等待長者確認之前的留言。',
                    '请等待长者确认之前的留言。',
                  ),
                ),
              FilledButton.icon(
                icon: const Icon(Icons.send_outlined),
                onPressed: family.queueFull
                    ? null
                    : () {
                        if (draft.text.trim().isEmpty ||
                            draft.text.length > 500) {
                          return;
                        }
                        family.send(draft.text);
                        draft.clear();
                        FocusScope.of(context).unfocus();
                      },
                label: Text(w.pick('Send message', '傳送留言', '发送留言')),
              ),
              if (!local)
                Text(
                  w.pick(
                    'You will be reminded after 30 minutes without confirmation.',
                    '若 30 分鐘後仍未確認，將提醒您。',
                    '若 30 分钟后仍未确认，将提醒您。',
                  ),
                ),
            ],
          ] else if (link['code'] != null) ...[
            Text(
              w.pick(
                'Share only with your caregiver. Valid for 10 minutes.',
                '只告訴您的照護者，10 分鐘內有效。',
                '只告诉您的照护者，10 分钟内有效。',
              ),
            ),
            SelectableText(
              local
                  ? (link['code'] as String)
                        .replaceAllMapped(
                          RegExp(r'.{4}'),
                          (match) => '${match[0]} ',
                        )
                        .trim()
                  : link['code'],
              style: Theme.of(context).textTheme.headlineMedium,
            ),
          ] else if (link['pin'] != null) ...[
            Text(
              w.pick(
                'Compare these digits with the other phone before approving.',
                '請先與對方核對以下號碼，再由長者確認。',
                '请先与对方核对以下号码，再由长者确认。',
              ),
            ),
            Text(link['pin'], style: Theme.of(context).textTheme.displaySmall),
            if (!care)
              FilledButton(
                onPressed: family.busy ? null : () => family.action('approve'),
                child: Text(
                  w.pick('Digits match, pair now', '號碼相同，確認配對', '号码相同，确认配对'),
                ),
              ),
          ],
          TextButton(
            onPressed: family.busy
                ? null
                : () async {
                    if (await confirm('$cancel?', cancel) && mounted) {
                      await family.action('cancel');
                    }
                  },
            child: Text(cancel),
          ),
        ],
      ];
      final rows = care ? family.messages.reversed.toList() : <FamilyMessage>[];
      return ListView.builder(
        padding: const EdgeInsets.all(18),
        itemCount: rows.length + 1,
        itemBuilder: (context, i) => i == 0
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final item in controls)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      // Keep text fields and codes separate from the role switch
                      // in Android's accessibility tree.
                      child: Semantics(container: true, child: item),
                    ),
                ],
              )
            : history(rows[i - 1], w),
      );
    },
  );
}

class CaregiverDashboard extends StatelessWidget {
  const CaregiverDashboard({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(Words(context).pick('Caregiver', '照護者', '照护者'))),
    body: const SafeArea(child: FamilyPanel()),
  );
}
