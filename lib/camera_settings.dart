import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'camera_link.dart';
import 'message_test_panel.dart';
import 'words.dart';

class CameraSettings extends StatefulWidget {
  const CameraSettings({
    super.key,
    required this.link,
    required this.connected,
    required this.stand,
  });
  final CameraLink link;
  final bool connected, stand;
  @override
  State<CameraSettings> createState() => _CameraSettingsState();
}

class _CameraSettingsState extends State<CameraSettings> {
  bool busy = false;
  String address = '', feedback = '';

  @override
  void initState() {
    super.initState();
    widget.link.pairing('Address').then((ip) {
      if (mounted && ip != null) setState(() => address = ip);
    });
  }

  Future<void> connect({bool edit = false, bool forget = false}) async {
    final w = Words(context), link = widget.link;
    if (busy || link.active) return;
    setState(() => busy = true);
    var ip = address;
    final first = edit && address.isEmpty;
    try {
      if (edit) {
        final form = GlobalKey<FormState>();
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(
              first
                  ? w.pick('Pair camera', '配對相機', '配对相机')
                  : w.pick('Update camera IP', '更新相機 IP', '更新相机 IP'),
            ),
            content: SingleChildScrollView(
              child: Form(
                key: form,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      first
                          ? w.pick(
                              'Use the same Wi-Fi. Enter the IP on the camera, then confirm with its KEY button.',
                              '連上同一個 Wi-Fi，輸入相機畫面上的 IP，再按相機的 KEY 確認。',
                              '连上同一个 Wi-Fi，输入相机画面上的 IP，再按相机的 KEY 确认。',
                            )
                          : w.pick(
                              'Enter the new IP for this camera. To switch cameras, forget this one first.',
                              '輸入這台相機的新 IP。若要換相機，請先解除配對。',
                              '输入这台相机的新 IP。若要换相机，请先解除配对。',
                            ),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      initialValue: ip,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      autocorrect: false,
                      enableSuggestions: false,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'IP',
                        hintText: '192.168.1.14',
                      ),
                      validator: (v) {
                        final parts = (v ?? '').split('.');
                        if (parts.length == 4 &&
                            parts.every(
                              (s) =>
                                  s.isNotEmpty &&
                                  s.length <= 3 &&
                                  int.tryParse(s).toString() == s &&
                                  int.parse(s) <= 255,
                            )) {
                          return null;
                        }
                        return w.pick(
                          'Check the camera IP.',
                          '請檢查相機 IP。',
                          '请检查相机 IP。',
                        );
                      },
                      onChanged: (v) => ip = v.trim(),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: Text(w.pick('Cancel', '取消', '取消')),
              ),
              FilledButton(
                onPressed: () {
                  if (form.currentState!.validate()) Navigator.pop(c, true);
                },
                child: Text(
                  first
                      ? w.pick('Continue', '繼續', '继续')
                      : w.pick('Verify', '驗證', '验证'),
                ),
              ),
            ],
          ),
        );
        if (ok != true || !mounted || link.active) return;
      }
      if (forget || first) await link.disarm();
      if (!mounted) return;
      setState(() => feedback = w.pick('Connecting…', '連線中…', '连接中…'));
      String? result;
      if (first) {
        final label = await link.pairing('Request', ip: ip);
        if (label != null && label.isNotEmpty) {
          if (!mounted || link.active) {
            await link.pairing('Cancel', label: label);
            return;
          }
          result = await showDialog<String>(
            context: context,
            barrierDismissible: false,
            builder: (_) => _ConfirmCamera(link: link, label: label),
          );
          if (result == null) {
            await link.pairing('Cancel', label: label);
            result = await link.pairing('Address');
            if (result == '') result = null;
          }
        }
      } else {
        result = await link.pairing(forget ? 'Forget' : 'Pair', ip: ip);
      }
      if (mounted) {
        setState(() {
          address = result ?? address;
          feedback = result == null
              ? w.pick(
                  'Not verified. Check Wi-Fi and the IP, then retry while the camera is monitoring.',
                  '未能驗證。請檢查 Wi-Fi 和 IP，等相機進入偵測畫面再試。',
                  '未能验证。请检查 Wi-Fi 和 IP，等相机进入检测画面再试。',
                )
              : forget
              ? ''
              : w.pick('Camera verified', '已驗證相機', '已验证相机');
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> arm(bool enable) async {
    final link = widget.link,
        w = Words(context),
        number = link.recipient,
        stand = link.board;
    if (!enable) {
      await link.disarm();
      return;
    }
    var suspects = false;
    setState(() => busy = true);
    try {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (c) => StatefulBuilder(
          builder: (c, update) => AlertDialog(
            title: Text(w.pick('Share fall videos?', '分享跌倒影片？', '分享摔倒视频？')),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '+$number\n\n${w.pick("With consent, send a video MMS after an uncancelled stand SOS. Charges may apply. Keep the app in front.", "請先取得拍攝同意。若未取消底座求救，手機會傳送影片多媒體訊息，可能收費。請保持應用程式在前景。", "请先取得拍摄同意。若未取消底座求助，手机会发送视频彩信，可能收费。请保持应用在前台。")}',
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      w.pick('Include suspected falls', '包括疑似跌倒', '包括疑似摔倒'),
                    ),
                    subtitle: Text(
                      w.pick(
                        'Requires the camera’s suspect mode. Also starts SOS.',
                        '相機也須啟用疑似模式，會啟動求救倒數。',
                        '相机也须启用疑似模式，会启动求助倒计时。',
                      ),
                    ),
                    value: suspects,
                    onChanged: (v) => update(() => suspects = v),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: Text(w.pick('Cancel', '取消', '取消')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: Text(w.pick('Enable', '啟用', '启用')),
              ),
            ],
          ),
        ),
      );
      if (accepted != true || !mounted) return;
      if (await const MethodChannel(
            'tapcall/device',
          ).invokeMethod<bool>('allowSms') !=
          true) {
        throw StateError('permission');
      }
      if (mounted && widget.connected && widget.stand) {
        await link.arm(number, stand, suspects);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => feedback = w.pick(
            'Check messaging permission.',
            '請檢查訊息權限。',
            '请检查短信权限。',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> launch() async {
    final link = widget.link, w = Words(context), number = link.recipient;
    if (busy || link.active) return;
    setState(() => busy = true);
    try {
      if (!mounted) return;
      await link.start(
        test: true,
        pre: 10,
        suspects: false,
        number: number,
        fall: w.pick(
          'A fall was detected. Please check on me.',
          '偵測到跌倒，請聯絡我確認平安。',
          '检测到摔倒，请联系我确认平安。',
        ),
        suspect: w.pick(
          'I may have fallen. Please check on me.',
          '我可能跌倒了，請聯絡我確認平安。',
          '我可能摔倒了，请联系我确认平安。',
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              w.pick('Allow messaging to send MMS.', '請允許傳送訊息。', '请允许发送短信和彩信。'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String status(Words w, Object? key) => switch (key) {
    'connecting' => w.pick(
      'Allow USB access and wait for the camera.',
      '請允許 USB 存取並等待相機啟動。',
      '请允许 USB 访问并等待相机启动。',
    ),
    'unplugged' => w.pick(
      'Connect one camera by USB OTG.',
      '請透過 USB OTG 連接一台相機。',
      '请通过 USB OTG 连接一台相机。',
    ),
    'denied' => w.pick('USB access denied.', '未獲 USB 存取權。', '未获 USB 访问权限。'),
    'busy' => w.pick(
      'Stop the other camera script first.',
      '請先停止其他相機程式。',
      '请先停止其他相机脚本。',
    ),
    'watching' =>
      widget.link.trial
          ? w.pick('Testing locally · no alerts', '本機測試中，不發出警報', '本机测试中，不发出警报')
          : w.pick(
              'Camera live · keep this app in front',
              '正在監測，請保持在前景',
              '正在监测，请保持在前台',
            ),
    'done' => w.pick('Session finished', '本次已結束', '本次已结束'),
    'wireless' => w.pick(
      'Receiving via Wi-Fi',
      '正在透過 Wi-Fi 接收',
      '正在通过 Wi-Fi 接收',
    ),
    'recording' => w.pick('Saving event video', '正在儲存事件影片', '正在保存事件视频'),
    'rejected' => w.pick('MMS rejected by carrier', '電訊商拒絕多媒體訊息', '运营商拒绝彩信'),
    'credit' => w.pick('Insufficient credit', '餘額不足', '余额不足'),
    'accepted' => w.pick(
      'Carrier accepted · receipt unknown',
      '電訊商已接受，未確認送達',
      '运营商已接受，未确认送达',
    ),
    'tested' => w.pick(
      'Video received and packed. Nothing sent.',
      '已收到影片並完成封裝，未傳送。',
      '已收到视频并完成打包，未发送。',
    ),
    'waiting' => w.pick(
      'Video ready · waiting for SOS',
      '影片已就緒，等待 SOS 確認',
      '视频已就绪，等待 SOS 确认',
    ),
    'preparing' => w.pick('Preparing MMS', '正在準備多媒體訊息', '正在准备彩信'),
    'pending' => w.pick('Waiting for carrier result', '等候電訊商回覆', '等待运营商回复'),
    'submitted' => w.pick(
      'MMS submitted · receipt unknown',
      '多媒體訊息已提交，未確認收件',
      '彩信已提交，未确认收件',
    ),
    'carrier' => w.pick(
      'Check SIM and MMS support.',
      '請檢查 SIM 卡及多媒體訊息服務。',
      '请检查 SIM 卡和彩信服务。',
    ),
    'cancelled' => w.pick(
      'Cancelled · no video sent',
      '已取消，未傳送影片',
      '已取消，未发送视频',
    ),
    'permission' => w.pick(
      'Check messaging permission and SOS number.',
      '請檢查訊息權限與緊急號碼。',
      '请检查短信权限和紧急号码。',
    ),
    'size' => w.pick(
      'Video too large for this carrier.',
      '影片超出電訊商限制。',
      '视频超出运营商限制。',
    ),
    'missing' || 'expired' => w.pick('No video available', '沒有可用影片', '没有可用视频'),
    'unknown' => w.pick(
      'Submission unknown · no automatic retry',
      '提交結果不明，不會自動重試',
      '提交结果不明，不会自动重试',
    ),
    'failed' => w.pick(
      'Failed. Check the cable, camera script and MMS service.',
      '未成功，請檢查連接線、相機程式和多媒體訊息服務。',
      '未成功，请检查连接线、相机脚本和彩信服务。',
    ),
    _ => '',
  };

  @override
  Widget build(BuildContext context) {
    final link = widget.link, w = Words(context);
    return ListenableBuilder(
      listenable: link,
      builder: (_, child) {
        final d = link.data, active = link.active;
        final state = status(w, d['state']),
            delivery = status(w, d['delivery']);
        final bytes = d['bytes'] as int? ?? 0;
        final title = w.pick('SOS video and messaging', '求救影片與訊息', '求助视频与消息');
        return Card(
          child: ExpansionTile(
            leading: const Icon(Icons.videocam_outlined),
            title: Text(title),
            subtitle: Text(
              state.isEmpty
                  ? w.pick(
                      'Test SMS and video MMS',
                      '測試短訊和影片多媒體訊息',
                      '测试短信和视频彩信',
                    )
                  : state,
            ),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MessageTestPanel(link: link),
              if (link.recipient.isEmpty)
                Text(
                  w.pick(
                    'Choose an SOS contact first.',
                    '請先選擇緊急聯絡人。',
                    '请先选择紧急联系人。',
                  ),
                ),
              const Divider(),
              Text(
                w.pick(
                  'Bluetooth alerts · Wi-Fi video',
                  '藍牙警報 · Wi-Fi 影片',
                  '蓝牙警报 · Wi-Fi 视频',
                ),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(
                w.pick(
                  'Keep the camera on its monitoring screen. Pairing does not send a video.',
                  '請讓相機停留在偵測畫面。配對不會傳送影片。',
                  '请让相机停留在检测画面。配对不会发送视频。',
                ),
              ),
              if (address.isNotEmpty)
                Text('${w.pick("Paired", "已配對", "已配对")} · $address'),
              if (feedback.isNotEmpty) Text(feedback),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: busy || active
                        ? null
                        : () => connect(edit: true),
                    child: Text(
                      address.isEmpty
                          ? w.pick('Pair camera', '配對相機', '配对相机')
                          : w.pick('Edit pairing', '更改配對', '更改配对'),
                    ),
                  ),
                  if (address.isNotEmpty) ...[
                    OutlinedButton(
                      onPressed: busy || active ? null : () => connect(),
                      child: Text(
                        w.pick('Check Wi-Fi', '測試 Wi-Fi', '测试 Wi-Fi'),
                      ),
                    ),
                    TextButton(
                      onPressed: busy || active
                          ? null
                          : () => connect(forget: true),
                      child: Text(w.pick('Forget', '解除配對', '解除配对')),
                    ),
                  ],
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  w.pick('Send video after SOS', '求救後傳送影片', '求助后发送视频'),
                ),
                subtitle: Text(
                  link.armed
                      ? '+${link.recipient}'
                      : link.shadow
                      ? w.pick(
                          'Turn off shadow mode first.',
                          '請先關閉靜默測試。',
                          '请先关闭静默测试。',
                        )
                      : w.pick(
                          'Pair the camera, connect the stand and turn on stand vision.',
                          '請配對相機、連接底座並開啟底座視覺。',
                          '请配对相机、连接底座并开启底座视觉。',
                        ),
                ),
                value: link.armed,
                onChanged:
                    busy ||
                        (!link.armed &&
                            (!widget.stand ||
                                !widget.connected ||
                                address.isEmpty ||
                                !link.eligible ||
                                active))
                    ? null
                    : arm,
              ),
              if (delivery.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    '$delivery${bytes > 0 ? " · ${(bytes / 1024).ceil()} KB" : ""}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              if (active && link.trial)
                FilledButton.tonal(
                  onPressed: link.stop,
                  child: Text(w.pick('Stop camera', '停止相機', '停止相机')),
                )
              else if (!active) ...[
                const SizedBox(height: 14),
                OutlinedButton(
                  onPressed: busy || link.armed ? null : launch,
                  child: Text(
                    w.pick(
                      'USB · 28 s self-test · no sending',
                      'USB · 28 秒自檢，不傳送',
                      'USB · 28 秒自检，不发送',
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _ConfirmCamera extends StatefulWidget {
  final CameraLink link;
  final String label;

  const _ConfirmCamera({required this.link, required this.label});

  @override
  State<_ConfirmCamera> createState() => _ConfirmCameraState();
}

class _ConfirmCameraState extends State<_ConfirmCamera> {
  @override
  void initState() {
    super.initState();
    unawaited(_wait());
  }

  Future<void> _wait() async {
    final result = await widget.link.pairing('Finish', label: widget.label);
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) {
      Navigator.of(context).removeRoute(route, result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = Words(context);
    return AlertDialog(
      title: Text(w.pick('Confirm on camera', '在相機上確認', '在相机上确认')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FittedBox(
              child: Text(
                widget.label,
                style: const TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 2,
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              w.pick(
                'If the labels match, hold KEY on the camera for 2 seconds, then release. You have 45 seconds.',
                '兩邊顯示的標記相同時，長按相機 KEY 鍵 2 秒再放開。請在 45 秒內完成。',
                '两边显示的标记相同时，长按相机 KEY 键 2 秒再松开。请在 45 秒内完成。',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(w.pick('Cancel', '取消', '取消')),
        ),
      ],
    );
  }
}
