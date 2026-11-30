import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'fall_alert.dart';
import 'fall_detection.dart';
import 'fall_monitor.dart';
import 'words.dart';

class FallSettings extends StatefulWidget {
  const FallSettings({super.key, required this.monitor});
  final FallMonitor monitor;
  @override
  State<FallSettings> createState() => _FallSettingsState();
}

class _FallSettingsState extends State<FallSettings> {
  bool saving = false;
  Future<void> change(String key, Object value) async {
    final m = widget.monitor;
    setState(() => saving = true);
    try {
      if ((key == 'enabled' &&
              value == true &&
              m.mode == FallMode.standVision) ||
          (key == 'mode' && value == FallMode.standVision.name && m.enabled)) {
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
        bool v => await m.prefs.setBool('fall.$key', v),
        int v => await m.prefs.setInt('fall.$key', v),
        String v => await m.prefs.setString('fall.$key', v),
        _ => false,
      };
      if (!ok) throw StateError('save');
      if (key == 'enabled' || key == 'mode') m.refresh();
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
        const SizedBox(height: 16),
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
              contentPadding: EdgeInsets.zero,
              title: Text(w.pick('Enable fall detection', '開啟跌倒偵測', '开启摔倒检测')),
              value: m.enabled,
              onChanged: saving ? null : (v) => change('enabled', v),
            ),
            choices(
              w.pick('Mode', '模式', '模式'),
              FallMode.values,
              m.mode,
              (v) => modeLabel(w, v),
              (v) => change('mode', v.name),
            ),
            if (m.mode == FallMode.standVision)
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
              [10, 15, 30],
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
                  "Listen after the prompt using Android's offline recognizer",
                  "提示後使用 Android 離線語音辨識",
                  "提示后使用 Android 离线语音识别",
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
                    Text(modeLabel(w, r?.mode ?? m.mode)),
                    Text(
                      '${w.pick("Fall score", "跌倒分數", "摔倒分数")} · ${((r?.score ?? 0) * 100).round()}%',
                    ),
                    LinearProgressIndicator(value: r?.score ?? 0),
                    if (r != null)
                      Text(
                        '${r.mode == FallMode.carried ? w.pick('Free fall / impact / spin / tilt / quiet', '失重／衝擊／轉速／傾角／靜止', '失重／冲击／转速／倾角／静止') : w.pick('Drop / shape / dwell / quiet / quality', '下降／形狀／停留／靜止／品質', '下降／形状／停留／静止／质量')}\n${r.features.map((v) => '${(v * 100).round()}%').join(' · ')}',
                      ),
                    if (m.unavailable)
                      Text(
                        w.pick(
                          'Input unavailable. Check hardware and permission.',
                          '輸入不可用，請檢查硬體及權限。',
                          '输入不可用，请检查硬件及权限。',
                        ),
                      )
                    else if (!m.enabled)
                      Text(w.pick('Live monitoring off', '即時偵測已關閉', '实时检测已关闭'))
                    else if (r == null)
                      Text(w.pick('Collecting samples…', '正在收集樣本…', '正在收集样本…')),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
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
                  '${e.demo ? w.pick("Demo · ", "示範 · ", "演示 · ") : ""}${e.outcome == "canceled" ? w.pick("Canceled", "已取消", "已取消") : w.pick("SOS triggered", "已啟動緊急呼叫", "已启动紧急呼叫")}',
                ),
                subtitle: Text(
                  '${modeLabel(w, e.mode)} · ${(e.score * 100).round()}%\n${e.at.toLocal().toString().split(".").first}',
                ),
              ),
          ],
        );
      },
    );
  }
}
