import 'dart:async';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'fall_alert.dart';
import 'fall_detection.dart';
import 'fall_monitor.dart';
import 'camera_settings.dart';
import 'words.dart';

class FallSettings extends StatefulWidget {
  const FallSettings({super.key, required this.monitor});
  final FallMonitor monitor;
  @override
  State<FallSettings> createState() => _FallSettingsState();
}

class _FallSettingsState extends State<FallSettings> {
  Timer? refreshTimer;
  @override
  void initState() {
    super.initState();
    widget.monitor.checkHardware();
    refreshTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => widget.monitor.checkHardware(),
    );
  }

  @override
  void dispose() {
    refreshTimer?.cancel();
    super.dispose();
  }

  Widget readiness(Words w, FallMonitor m) {
    final c = m.capabilities;
    String status(String key) => c[key] == null
        ? '—'
        : c[key] == true
        ? w.pick('Ready', '就緒', '就绪')
        : w.pick('Off', '關閉', '关闭');
    Widget permission(String label, String key, String method) => ListTile(
      title: Text(label),
      subtitle: Text(status(key)),
      trailing: c[key] == false
          ? TextButton(
              onPressed: () async {
                try {
                  await FallMonitor.device.invokeMethod(method);
                } on PlatformException {
                  return;
                }
                await m.checkHardware();
              },
              child: Text(w.pick('Settings', '設定', '设置')),
            )
          : null,
    );
    return Card(
      child: Column(
        children: [
          ListTile(
            title: Text(
              w.pick('Hardware & background readiness', '硬體與背景監測', '硬件与后台监测'),
            ),
          ),
          ListTile(
            title: Text(w.pick('Accelerometer', '加速度計', '加速度计')),
            subtitle: Text(
              [
                c['hasAccelerometer'] == false
                    ? w.pick('Unavailable', '不可用', '不可用')
                    : c['accelerometerName'] ?? '—',
                if (c['hasAccelerometer'] == true)
                  c['accelerometerWakeUp'] == true
                      ? w.pick('Wake-up', '可喚醒', '可唤醒')
                      : w.pick('Non-wake-up', '不可喚醒', '不可唤醒'),
                '${w.pick("Wake lock", "喚醒鎖", "唤醒锁")} · ${status("usingWakeLock")}',
              ].join(' · '),
            ),
          ),
          ListTile(
            title: Text(w.pick('Gyroscope', '陀螺儀', '陀螺仪')),
            subtitle: Text(
              c['hasGyroscope'] == false
                  ? w.pick(
                      'Not needed — accelerometer-only',
                      '僅需加速度計',
                      '仅需加速度计',
                    )
                  : status('hasGyroscope'),
            ),
          ),
          permission(
            w.pick('Notifications', '通知', '通知'),
            'notificationsGranted',
            'requestNotifications',
          ),
          permission(
            w.pick('Full-screen lock alert', '鎖定畫面全螢幕警示', '锁屏全屏提醒'),
            'canUseFullScreenIntent',
            'openFullScreenIntentSettings',
          ),
          permission(
            w.pick('Battery optimization exemption', '電池最佳化豁免', '电池优化豁免'),
            'ignoringBatteryOptimizations',
            'requestIgnoreBatteryOptimizations',
          ),
          if (m.carriedEnabled)
            ListTile(
              title: Text(
                '${(c["liveG"] as num?)?.toStringAsFixed(2) ?? "—"} g · ${w.pick("Samples", "樣本", "样本")} ${c["sampleCount"] ?? 0} · ${w.pick("Gaps", "中斷", "中断")} ${c["gapCount"] ?? 0}',
              ),
              subtitle: Text(
                '${w.pick("Score", "分數", "分数")} · ${(c["lastScore"] as num?)?.toStringAsFixed(3) ?? "—"} · ${status("serviceRunning")}',
              ),
            ),
        ],
      ),
    );
  }

  bool saving = false;
  Future<void> change(String key, Object value) async {
    final m = widget.monitor;
    setState(() => saving = true);
    try {
      if (key == 'stand' && value == true && !m.standConnected) {
        if (await const MethodChannel(
              'tapcall/device',
            ).invokeMethod<bool>('allowFallCamera') !=
            true) {
          throw StateError('camera');
        }
      }
      if (key == 'voice' &&
          value == true &&
          await const MethodChannel(
                'tapcall/device',
              ).invokeMethod<bool>('allowFallVoice') !=
              true) {
        throw StateError('Offline recognition unavailable');
      }
      final ok = switch (value) {
        bool v when key == 'carried' => await m.setDetectionEnabled(
          FallMode.carried,
          v,
        ),
        bool v when key == 'stand' => await m.setDetectionEnabled(
          FallMode.standVision,
          v,
        ),
        bool v => await m.prefs.setBool('fall.$key', v),
        int v => await m.prefs.setInt('fall.$key', v),
        String v => await m.prefs.setString('fall.$key', v),
        _ => false,
      };
      if (!ok) throw StateError('save');
      if ((key == 'stand' && value == false) ||
          (key == 'shadow' && value == true)) {
        await m.camera.disarm();
      }
      if (key == 'carried' || key == 'stand') {
        m.refresh(
          source: key == 'carried' ? FallMode.carried : FallMode.standVision,
          arm: key == 'carried' && value == true,
        );
      } else if (key != 'voice') {
        await m.nativeConfig(update: true);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              Words(context).pick(
                'Change unavailable. Check app permissions.',
                '無法變更，請檢查應用程式權限。',
                '无法更改，请检查应用权限。',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = Words(context), m = widget.monitor;
    Widget choices<T>(
      String title,
      List<T> values,
      T current,
      String Function(T) text,
      void Function(T) select,
    ) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        Wrap(
          spacing: 8,
          children: [
            for (final v in values)
              ChoiceChip(
                label: Text(text(v)),
                selected: v == current,
                onSelected: saving ? null : (_) => select(v),
              ),
          ],
        ),
        const SizedBox(height: 12),
      ],
    );
    return ListenableBuilder(
      listenable: m,
      builder: (_, _) {
        final r = m.reading, history = FallHistory(m.prefs);
        final events = history.events;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SwitchListTile(
              title: Text(
                w.pick('Phone carried detection', '隨身手機偵測', '随身手机检测'),
              ),
              subtitle: Text(
                w.pick(
                  'Phone motion sensors while carried (all rooms & outdoors)',
                  '隨身攜帶手機時以動態感測器偵測（全屋及戶外）',
                  '随身携带手机时以动态传感器检测（全屋及户外）',
                ),
              ),
              value: m.carriedEnabled,
              onChanged: saving ? null : (v) => change('carried', v),
            ),
            SwitchListTile(
              title: Text(
                w.pick('Call Stand vision detection', '通話底座視覺偵測', '通话底座视觉检测'),
              ),
              subtitle: Text(w.standVisionStatus(m.standConnected)),
              value: m.standEnabled,
              onChanged: saving ? null : (v) => change('stand', v),
            ),
            CameraSettings(
              link: m.camera,
              connected: m.standConnected,
              stand: m.standEnabled,
            ),
            SwitchListTile(
              title: Text(w.pick('Shadow mode', '靜默測試', '静默测试')),
              subtitle: Text(
                m.desktopControlled
                    ? w.pick(
                        'Controlled by the connected Mac',
                        '由已連接的 Mac 控制',
                        '由已连接的 Mac 控制',
                      )
                    : w.pick(
                        'Save detections locally without alarms or SOS',
                        '僅記錄偵測結果，不響鈴或呼救',
                        '仅记录检测结果，不响铃或呼救',
                      ),
              ),
              value: m.shadowMode,
              onChanged: saving || m.desktopControlled
                  ? null
                  : (v) => change('shadow', v),
            ),
            if (m.carriedEnabled) ...[
              readiness(w, m),
              choices(
                w.pick('Detection engine', '偵測引擎', '检测引擎'),
                FallDetector.values,
                m.detector,
                (v) => v == FallDetector.neural
                    ? w.pick('Neural Network (v2)', '神經網路 (v2)', '神经网络 (v2)')
                    : w.pick(
                        'Phone Threshold Only (No NN)',
                        '純手機閾值（無神經網路）',
                        '纯手机阈值（无神经网络）',
                      ),
                (v) => change('detector', v.name),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  m.detector == FallDetector.neural
                      ? w.pick(
                          'Uses the trained 8-feature MLP to separate real falls from drops and daily motion.',
                          '使用已訓練的 8 特徵神經網路區分真實跌倒、手機掉落與日常動作。',
                          '使用已训练的 8 特征神经网络区分真实摔倒、手机掉落与日常动作。',
                        )
                      : w.pick(
                          'Uses raw accelerometer impact, unloading, and tilt rules without the neural network (for A/B comparison).',
                          '僅使用手機加速度計衝擊、失重與傾角規則，不使用神經網路（方便對比差異）。',
                          '仅使用手机加速度计冲击、失重与倾角规则，不使用神经网络（方便对比差异）。',
                        ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
            if (!m.standConnected && m.standEnabled)
              Text(
                w.pick(
                  'Aim the front camera at an empty, well-lit room before enabling. Keep the stand still.',
                  '開啟前，請將前鏡頭對準明亮的空房間並固定底座。',
                  '开启前，请将前置镜头对准明亮的空房间并固定底座。',
                ),
              ),
            choices(
              w.pick('Sensitivity', '靈敏度', '灵敏度'),
              FallSensitivity.values,
              m.sensitivity,
              (v) => [
                w.pick('Low', '低', '低'),
                w.pick('Balanced', '均衡', '均衡'),
                w.pick('High', '高', '高'),
              ][v.index],
              (v) => change('sensitivity', v.name),
            ),
            choices(
              w.pick('Countdown', '倒數', '倒计时'),
              [15, 30, 45],
              m.seconds,
              (v) => '${v}s',
              (v) => change('seconds', v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                w.pick("Say “I'm OK” to cancel", "說「我沒事」取消", "说“我没事”取消"),
              ),
              subtitle: Text(
                w.pick(
                  "Listen after the prompt using the offline recognizer",
                  "提示後使用離線語音辨識",
                  "提示后使用离线语音识别",
                ),
              ),
              value: m.prefs.getBool('fall.voice') ?? false,
              onChanged: saving ? null : (v) => change('voice', v),
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r != null && m.demoReading
                          ? w.pick('Simulation result', '模擬結果', '模拟结果')
                          : w.pick('Live telemetry', '即時數據', '实时数据'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (r?.cameraId != null)
                      Text(w.pick('Camera event', '相機事件', '相机事件'))
                    else if (r != null)
                      Text(
                        r.mode == FallMode.carried
                            ? '${modeLabel(w, FallMode.carried)} · ${m.detector == FallDetector.neural ? w.pick("Neural Network (v2)", "神經網路 (v2)", "神经网络 (v2)") : w.pick("Threshold Only (No NN)", "純閾值（無神經網路）", "纯阈值（无神经网络）")}'
                            : modeLabel(w, r.mode),
                      ),
                    if (r?.cameraId == null) ...[
                      Text(
                        '${w.pick("Fall score", "跌倒分數", "摔倒分数")} · ${((r?.score ?? 0) * 100).round()}%',
                      ),
                      LinearProgressIndicator(value: r?.score ?? 0),
                    ],
                    if (r != null && r.features.isNotEmpty)
                      Text(
                        '${r.mode == FallMode.carried ? w.pick('Unloading / peak / energy / jerk / tilt / stillness / pre-energy / vertical change', '卸載／峰值／能量／加加速度／傾角／靜止度／前段能量／垂直變化', '卸载／峰值／能量／加加速度／倾角／静止度／前段能量／垂直变化') : w.pick('Drop / shape / dwell / quiet / quality', '下降／形狀／停留／靜止／品質', '下降／形状／停留／静止／质量')}\n${r.features.map((v) => v.toStringAsFixed(2)).join(' · ')}',
                      ),
                    if (m.unavailable)
                      Text(
                        w.pick(
                          'Input unavailable. Check hardware and permission.',
                          '輸入不可用，請檢查硬體及權限。',
                          '输入不可用，请检查硬件及权限。',
                        ),
                      )
                    else if (!m.enabled && !m.camera.active)
                      Text(w.pick('Live monitoring off', '即時偵測已關閉', '实时检测已关闭'))
                    else if (r == null)
                      Text(w.pick('Collecting samples…', '正在收集樣本…', '正在收集样本…')),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (!m.shadowMode)
              Text(
                w.pick(
                  'Demos start the real SOS countdown. Use a test contact.',
                  '示範會啟動真正的緊急呼叫倒數，請使用測試聯絡人。',
                  '演示会启动真正的紧急呼叫倒计时，请使用测试联系人。',
                ),
              ),
            for (final mode in FallMode.values)
              OutlinedButton(
                onPressed: () => m.simulate(mode),
                child: Text(
                  mode == FallMode.carried
                      ? w.pick(
                          'Simulate Carried Fall (IMU)',
                          '模擬隨身跌倒 (IMU)',
                          '模拟随身摔倒 (IMU)',
                        )
                      : w.pick(
                          'Simulate Stand Vision Fall (CV)',
                          '模擬底座視覺跌倒 (CV)',
                          '模拟底座视觉摔倒 (CV)',
                        ),
                ),
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(w.pick('Fall Event History', '跌倒記錄', '摔倒记录')),
              trailing: TextButton(
                onPressed: events.isEmpty
                    ? null
                    : () async {
                        await history.clear();
                        if (mounted) setState(() {});
                      },
                child: Text(w.pick('Clear', '清除', '清除')),
              ),
            ),
            for (final e in events)
              ListTile(
                title: Text(
                  '${e.demo ? w.pick("Demo · ", "示範 · ", "演示 · ") : ""}${e.outcome == "shadow_detected"
                      ? w.pick("Shadow detection", "靜默偵測", "静默检测")
                      : e.outcome == "canceled"
                      ? w.pick("Canceled", "已取消", "已取消")
                      : w.pick("SOS triggered", "已啟動緊急呼叫", "已启动紧急呼叫")}',
                ),
                subtitle: Text(
                  '${e.score < 0 ? w.pick('Edge camera', '邊緣相機', '边缘相机') : '${modeLabel(w, e.mode)} · ${(e.score * 100).round()}%'}\n${e.at.toLocal().toString().split(".").first}',
                ),
              ),
          ],
        );
      },
    );
  }
}
