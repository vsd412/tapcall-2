import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'camera_link.dart';
import 'words.dart';

class CameraSettings extends StatefulWidget {
  const CameraSettings({super.key, required this.link});
  final CameraLink link;
  @override
  State<CameraSettings> createState() => _CameraSettingsState();
}

class _CameraSettingsState extends State<CameraSettings> {
  int pre = 10;
  bool suspects = false, busy = false;
  Future<void> launch(bool test) async {
    final link = widget.link, w = Words(context), number = link.recipient;
    if (busy || link.active) return;
    setState(() => busy = true);
    try {
      if (!test) {
        if (!link.eligible) return;
        final accepted = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(
              w.pick(
                'Send video to SOS contact?',
                '傳送影片給緊急聯絡人？',
                '发送视频给紧急联系人？',
              ),
            ),
            content: Text(
              '+$number\n\n${w.pick('With consent, record for 5 minutes. If SOS is not cancelled, the phone will also send a video by MMS. Charges may apply. Keep this app in front.', '請先取得拍攝同意。監測 5 分鐘，若未取消 SOS，手機會另發含影片的多媒體訊息，可能收費。請保持應用程式在前景。', '请先取得拍摄同意。监测 5 分钟，若未取消 SOS，手机会另发含视频的彩信，可能收费。请保持应用在前台。')}',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: Text(w.pick('Cancel', '取消', '取消')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: Text(w.pick('Start this session', '開始本次監測', '开始本次监测')),
              ),
            ],
          ),
        );
        if (accepted != true || !mounted) return;
        if (await const MethodChannel(
              'tapcall/device',
            ).invokeMethod<bool>('allowSms') !=
            true) {
          throw StateError('permission');
        }
      }
      if (!mounted) return;
      await link.start(
        test: test,
        pre: pre,
        suspects: suspects,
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
    'recording' => w.pick('Saving event video', '正在儲存事件影片', '正在保存事件视频'),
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
        final title = w.pick(
          'USB camera · SOS video',
          'USB 相機 · 求救影片',
          'USB 相机 · 求助视频',
        );
        return Card(
          child: ExpansionTile(
            leading: const Icon(Icons.videocam_outlined),
            title: Text(title),
            subtitle: Text(
              state.isEmpty
                  ? w.pick(
                      'Local test or 5-minute MMS session',
                      '本機測試或 5 分鐘多媒體訊息監測',
                      '本机测试或 5 分钟彩信监测',
                    )
                  : state,
            ),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                w.pick(
                  'Use the phone camera script and a USB data cable. The camera keeps silent video on its card. No stand required.',
                  '使用手機聯動程式和 USB 數據線。無聲影片保存在相機記憶卡上，無需底座。',
                  '使用手机联动脚本和 USB 数据线。无声视频保存在相机存储卡上，无需底座。',
                ),
              ),
              if (delivery.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    '$delivery${bytes > 0 ? " · ${(bytes / 1024).ceil()} KB" : ""}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              if (active)
                FilledButton.tonal(
                  onPressed: link.stop,
                  child: Text(w.pick('Stop camera', '停止相機', '停止相机')),
                )
              else ...[
                const SizedBox(height: 14),
                Text(
                  w.pick(
                    'Before event · 10 s after',
                    '事件前錄影 · 事後 10 秒',
                    '事件前录像 · 事后 10 秒',
                  ),
                ),
                Wrap(
                  spacing: 12,
                  children: [
                    for (final sec in [5, 10])
                      ChoiceChip(
                        label: Text('$sec s'),
                        selected: pre == sec,
                        onSelected: busy
                            ? null
                            : (_) => setState(() => pre = sec),
                      ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    w.pick('Include suspected falls', '包括疑似跌倒', '包括疑似摔倒'),
                  ),
                  subtitle: Text(
                    w.pick(
                      'Also starts the SOS countdown.',
                      '疑似跌倒也會啟動 SOS 倒數。',
                      '疑似摔倒也会启动 SOS 倒计时。',
                    ),
                  ),
                  value: suspects,
                  onChanged: busy ? null : (v) => setState(() => suspects = v),
                ),
                OutlinedButton(
                  onPressed: busy ? null : () => launch(true),
                  child: Text(
                    w.pick(
                      '28 s self-test · no sending',
                      '28 秒自檢，不傳送',
                      '28 秒自检，不发送',
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                if (!link.eligible)
                  Text(
                    link.shadow
                        ? w.pick(
                            'Turn off shadow mode for live SOS.',
                            '正式求救需關閉靜默測試。',
                            '正式求助需关闭静默测试。',
                          )
                        : w.pick(
                            'Choose an SOS contact first.',
                            '請先選擇緊急聯絡人。',
                            '请先选择紧急联系人。',
                          ),
                  ),
                FilledButton(
                  onPressed: busy || !link.eligible
                      ? null
                      : () => launch(false),
                  child: Text(
                    w.pick(
                      'Start 5 min · SOS and MMS',
                      '開始 5 分鐘 · SOS 和多媒體訊息',
                      '开始 5 分钟 · SOS 和彩信',
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
