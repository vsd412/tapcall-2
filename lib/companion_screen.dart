import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'companion_mode.dart';
import 'contact_tile.dart';
import 'contacts.dart';
import 'preferences.dart';
import 'settings_hub.dart';
import 'words.dart';

String _switchLabel(Words w, AppRole target) => target == AppRole.senior
    ? w.pick('Switch to Senior Mode', '切換至長輩模式', '切换至老人模式')
    : w.pick('Switch to Caregiver Mode', '切換至照護者模式', '切换至照护者模式');

Future<void> confirmRole(BuildContext context, AppRole target) async {
  final w = Words(context);
  final label = _switchLabel(w, target);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(label),
      content: Text(
        target == AppRole.senior
            ? w.pick(
                'Return to the home buttons on this phone?',
                '返回這部手機的主畫面按鍵？',
                '返回这部手机的主屏按键？',
              )
            : w.pick(
                'Open the caregiver dashboard on this phone? Your home buttons will be available when you switch back.',
                '在這部手機開啟照護者面板？切換回來即可使用原有的主畫面按鍵。',
                '在这部手机打开照护者面板？切换回来即可使用原有的主屏按键。',
              ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(w.cancel)),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(label),
        ),
      ],
    ),
  );
  if (confirmed == true) {
    try {
      await setAppRole(target);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(w.error)));
      }
    }
  }
}

String _error(Words w, Object? failure) => switch (failure) {
  ApiFailure(code: 400) => w.pick(
    'Check the sender (up to 40 characters) and message (up to 400).',
    '請核對發送人（最多 40 字）及訊息（最多 400 字）。',
    '请核对发送人（最多 40 字）及消息（最多 400 字）。',
  ),
  StateError() => w.pick(
    'Could not save these settings.',
    '未能儲存設定。',
    '无法保存设置。',
  ),
  ApiFailure(code: 401) => w.pick(
    'Wrong PIN. Check the six digits on the senior phone.',
    'PIN 不正確，請核對長輩手機上的六位數字。',
    'PIN 不正确，请核对老人手机上的六位数字。',
  ),
  ApiFailure(code: 409) => w.pick(
    'The previous notice is still open.',
    '上一則通知仍開啟中。',
    '上一条通知仍未关闭。',
  ),
  ApiFailure(code: 429) => w.pick(
    'Too many PIN attempts. Try again in a minute.',
    '嘗試次數過多，請稍候一分鐘。',
    '尝试次数过多，请稍候一分钟。',
  ),
  ApiFailure(:final code) => w.pick(
    'Senior phone returned HTTP $code.',
    '長輩手機回傳 HTTP $code。',
    '老人手机返回 HTTP $code。',
  ),
  FormatException() || TypeError() => w.pick(
    'Unexpected dashboard response. Check the server address.',
    '面板回應格式有誤，請核對地址。',
    '面板响应格式有误，请核对地址。',
  ),
  _ => w.pick(
    'Cannot reach the senior phone. Check Wi-Fi, the address and the LAN dashboard.',
    '無法連接長輩手機，請檢查 Wi-Fi、地址和區域網絡面板。',
    '无法连接老人手机，请检查 Wi-Fi、地址和局域网面板。',
  ),
};

String _demo(Words w) => w.pick('Demo Preview', '示範預覽', '演示预览');
String _connect(Words w) => w.pick('Connection settings', '連線設定', '连接设置');

class CompanionScreen extends StatefulWidget {
  const CompanionScreen({super.key});
  @override
  State<CompanionScreen> createState() => _CompanionScreenState();
}

class _CompanionScreenState extends State<CompanionScreen> {
  final client = http.Client();
  late CompanionApi api = CompanionApi(
    SeniorConnection.read(preferences.value!),
    client,
  );
  late Future<SeniorSnapshot> snapshot = api.fetch();
  final sender = TextEditingController(), message = TextEditingController();
  bool sending = false;

  @override
  void dispose() {
    client.close();
    sender.dispose();
    message.dispose();
    super.dispose();
  }

  Future<void> setup() async {
    final settings = await showDialog<SeniorConnection>(
      context: context,
      builder: (_) => _ConnectionDialog(initial: api.connection),
    );
    if (!mounted || settings == null) return;
    setState(() {
      api = CompanionApi(settings, client);
      snapshot = api.fetch();
    });
  }

  Future<void> send() async {
    final w = Words(context);
    setState(() => sending = true);
    try {
      await api.sendNotice(sender.text, message.text);
      if (!mounted) return;
      message.clear();
      feedback(
        api.connection.demo
            ? w.pick('Added to demo feed', '已加入示範動態', '已加入演示动态')
            : w.pick('Notice sent', '通知已送出', '通知已发送'),
      );
    } catch (e) {
      if (mounted) feedback(_error(w, e));
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  void feedback(String text) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));

  Widget panel(String title, IconData icon, List<Widget> children) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final w = Words(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('TapCall'),
        actions: [
          TextButton.icon(
            onPressed: () => confirmRole(context, AppRole.senior),
            icon: const Icon(Icons.switch_account_outlined),
            label: Text(_switchLabel(w, AppRole.senior)),
          ),
        ],
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: FutureBuilder<SeniorSnapshot>(
              future: snapshot,
              builder: dashboard,
            ),
          ),
        ),
      ),
    );
  }

  Widget dashboard(BuildContext context, AsyncSnapshot<SeniorSnapshot> result) {
    final w = Words(context), p = w.pick;
    final refresh = p('Refresh', '重新整理', '刷新');
    final data = result.data;
    final busy = result.connectionState == ConnectionState.waiting;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Text(
          p('Caregiver Companion', '照護者模式', '照护者模式'),
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Chip(
              avatar: Icon(
                api.connection.demo ? Icons.visibility_outlined : Icons.wifi,
              ),
              label: Text(api.connection.demo ? _demo(w) : api.connection.host),
            ),
            IconButton(
              tooltip: refresh,
              onPressed: busy
                  ? null
                  : () => setState(() => snapshot = api.fetch()),
              icon: const Icon(Icons.refresh),
            ),
            TextButton.icon(
              onPressed: sending ? null : setup,
              icon: const Icon(Icons.tune),
              label: Text(_connect(w)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (busy)
          const LinearProgressIndicator()
        else if (result.hasError)
          panel(p('Connection issue', '連線問題', '连接问题'), Icons.wifi_off, [
            Text(_error(w, result.error)),
          ])
        else if (data != null) ...[
          panel(
            p('Senior phone status', '長輩手機狀態', '老人手机状态'),
            Icons.monitor_heart_outlined,
            [
              Wrap(
                spacing: 10,
                runSpacing: 6,
                children: [
                  Chip(label: Text(connectionLabel(w, data.status.stand))),
                  Chip(
                    label: Text(
                      data.status.lock
                          ? p('Elderly Lock on', '長輩鎖已開啟', '老人锁已开启')
                          : p('Elderly Lock off', '長輩鎖已關閉', '老人锁已关闭'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                [
                  data.status.language,
                  data.status.theme == 'dark'
                      ? p('Dark', '深色', '深色')
                      : p('Light', '淺色', '浅色'),
                  p(
                    '${data.status.count} home buttons',
                    '${data.status.count} 個按鍵',
                    '${data.status.count} 个按键',
                  ),
                ].join('  ·  '),
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        panel(p('Family notice', '家庭通知', '家庭通知'), Icons.chat_bubble_outline, [
          TextField(
            controller: sender,
            enabled: !sending,
            maxLength: 40,
            decoration: InputDecoration(
              labelText: p('Sender name', '發送人姓名', '发送人姓名'),
            ),
            onChanged: (_) => setState(() {}),
          ),
          TextField(
            controller: message,
            enabled: !sending,
            maxLength: 400,
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(labelText: p('Message', '訊息', '消息')),
            onChanged: (_) => setState(() {}),
          ),
          FilledButton.icon(
            onPressed:
                sending ||
                    sender.text.trim().isEmpty ||
                    message.text.trim().isEmpty
                ? null
                : send,
            icon: const Icon(Icons.send_outlined),
            label: Text(
              p('Send notice to senior’s screen', '傳送通知至長輩螢幕', '发送通知至老人屏幕'),
            ),
          ),
          for (final entry in api.demoNotices)
            ListTile(title: Text(entry.message), subtitle: Text(entry.sender)),
        ]),
        if (!busy && data != null) ...[
          const SizedBox(height: 12),
          panel(p('Home buttons', '主畫面按鍵', '主屏按键'), Icons.dashboard_outlined, [
            if (data.buttons.isEmpty)
              Text(p('No home buttons yet', '尚未設定按鍵', '尚未设置按键')),
            for (final b in data.buttons) _buttonTile(w, b),
          ]),
          const SizedBox(height: 12),
          panel(
            p('SOS history', 'SOS 紀錄', 'SOS 记录'),
            Icons.health_and_safety_outlined,
            [
              if (data.alerts.isEmpty)
                Text(p('No recent alerts', '近期沒有警報', '近期没有警报')),
              for (final alert in data.alerts) _alertTile(w, alert),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buttonTile(Words w, HomeButton b) {
    final utility = Utility.values.where((u) => u.name == b.name).firstOrNull;
    final item = b.number == null && utility != null
        ? UtilityItem(utility)
        : Person(b.name, b.number ?? '');
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(item.badge.$1),
      title: Text(item.title(w)),
      subtitle: b.number == null ? null : Text(b.number!),
      trailing: Text('P${b.page} · ${b.slot}'),
    );
  }

  Widget _alertTile(Words w, SeniorAlert alert) {
    final loc = MaterialLocalizations.of(context), coords = alert.coordinates;
    final date = loc.formatMediumDate(alert.time),
        time = loc.formatTimeOfDay(TimeOfDay.fromDateTime(alert.time));
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text('$date · $time'),
      subtitle: Text(
        coords ?? w.pick('Location unavailable', '未有位置資料', '暂无位置信息'),
      ),
      trailing: coords == null
          ? null
          : IconButton(
              tooltip: w.pick(
                'Copy Google Maps link',
                '複製 Google 地圖連結',
                '复制 Google 地图链接',
              ),
              icon: const Icon(Icons.copy),
              onPressed: () async {
                await Clipboard.setData(
                  ClipboardData(
                    text: Uri.https('maps.google.com', '/', {
                      'q': coords,
                    }).toString(),
                  ),
                );
                if (mounted) {
                  feedback(w.pick('Map link copied', '已複製地圖連結', '已复制地图链接'));
                }
              },
            ),
    );
  }
}

class _ConnectionDialog extends StatefulWidget {
  const _ConnectionDialog({required this.initial});
  final SeniorConnection initial;
  @override
  State<_ConnectionDialog> createState() => _ConnectionDialogState();
}

class _ConnectionDialogState extends State<_ConnectionDialog> {
  late final host = TextEditingController(text: widget.initial.host);
  late final pin = TextEditingController(text: widget.initial.pin);
  late bool demo = widget.initial.demo;
  final client = http.Client();
  bool busy = false;
  String? error;

  @override
  void dispose() {
    host.dispose();
    pin.dispose();
    client.close();
    super.dispose();
  }

  Future<void> apply() async {
    final w = Words(context),
        draft = demo
            ? SeniorConnection(widget.initial.host, widget.initial.pin, true)
            : SeniorConnection(host.text.trim(), pin.text, false);
    if (!demo &&
        (!draft.validHost || !RegExp(r'^[0-9]{6}$').hasMatch(pin.text))) {
      setState(
        () => error = w.pick(
          'Enter a phone URL and a six-digit PIN.',
          '請輸入手機網址和六位數 PIN。',
          '请输入手机网址和六位数 PIN。',
        ),
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (!demo) await CompanionApi(draft, client).status();
      if (!mounted) return;
      await draft.save(preferences.value!);
      if (mounted) Navigator.pop(context, draft);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = _error(w, e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = Words(context);
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        scrollable: true,
        title: Text(_connect(w)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(_demo(w)),
              value: demo,
              onChanged: busy
                  ? null
                  : (value) => setState(() {
                      demo = value;
                      error = null;
                    }),
            ),
            if (!demo) ...[
              TextField(
                controller: host,
                enabled: !busy,
                autocorrect: false,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                  labelText: w.pick('Senior phone URL', '長輩手機網址', '老人手机网址'),
                  hintText: 'http://192.168.1.42:8765',
                ),
              ),
              TextField(
                controller: pin,
                enabled: !busy,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                maxLength: 6,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'PIN'),
              ),
            ],
            if (busy) const LinearProgressIndicator(),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: Text(w.cancel),
          ),
          FilledButton(
            onPressed: busy ? null : apply,
            child: Text(
              demo ? w.save : w.pick('Test & connect', '測試並連線', '测试并连接'),
            ),
          ),
        ],
      ),
    );
  }
}
