import 'package:material_ui/material_ui.dart';
import 'checkin.dart';
import 'words.dart';

class CheckInSettings extends StatelessWidget {
  const CheckInSettings({
    super.key,
    required this.store,
    required this.changed,
    required this.simulate,
  });
  final CheckInStore store;
  final void Function(Future<void>) changed;
  final VoidCallback simulate;

  @override
  Widget build(BuildContext context) {
    final w = Words(context);
    final l = MaterialLocalizations.of(context);
    String stamp(DateTime date) {
      final local = date.toLocal();
      return '${l.formatShortDate(local)} · ${l.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
    }

    final history = store.history;
    final source = switch (store.lastActivitySource) {
      ActivitySource.touch => w.pick('Touch', '觸碰', '触碰'),
      ActivitySource.call => w.pick('Call', '通話', '通话'),
      ActivitySource.motion => w.pick(
        'Call Stand Motion',
        '底座感應到移動',
        '底座感应到移动',
      ),
      ActivitySource.checkin => w.pick('Manual Check-In', '手動簽到', '手动签到'),
      null => '',
    };
    Widget selector(
      String title,
      List<int> values,
      int current,
      String unit,
      Future<bool> Function(int) save,
    ) => ListTile(
      title: Text(title),
      trailing: DropdownButton<int>(
        value: current,
        items: [
          for (final v in values)
            DropdownMenuItem(value: v, child: Text('$v$unit')),
        ],
        onChanged: (v) {
          if (v != null) changed(save(v));
        },
      ),
    );
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SwitchListTile(
          title: Text(w.pick('Monitor inactivity', '監測無活動時間', '监测无活动时间')),
          value: store.enabled,
          onChanged: (v) => changed(store.enable(v)),
        ),
        selector(
          w.pick('Inactivity threshold', '無活動時限', '无活动时限'),
          CheckInStore.hours,
          store.inactivityHours,
          w.pick('h', '小時', '小时'),
          store.setHours,
        ),
        selector(
          w.pick('Wait after voice prompt', '語音提醒後等候時間', '语音提醒后等候时间'),
          CheckInStore.minutes,
          store.promptGraceMinutes,
          w.pick('m', '分鐘', '分钟'),
          store.setGrace,
        ),
        SwitchListTile(
          title: Text(
            w.pick(
              'Notify SOS contact by SMS if no response',
              '未回應時以短訊通知緊急聯絡人',
              '未回应时以短信通知紧急联系人',
            ),
          ),
          value: store.notifySms,
          onChanged: (v) => changed(store.setNotify(v)),
        ),
        Card(
          child: ListTile(
            title: Text(w.pick('Last Activity', '最近活動', '最近活动')),
            subtitle: Text(
              store.lastActivityAt == null
                  ? w.pick('No activity recorded', '暫無活動記錄', '暂无活动记录')
                  : '${stamp(store.lastActivityAt!)} · $source',
            ),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: simulate,
          child: Text(
            w.pick('Simulate Inactivity Prompt', '模擬無活動提醒', '模拟无活动提醒'),
          ),
        ),
        if (store.notifySms)
          Text(
            w.pick(
              'An unanswered simulation can send a test SMS to your SOS contact.',
              '模擬提醒如未獲回應，可能會傳送測試短訊給緊急聯絡人。',
              '模拟提醒如未获回应，可能会发送测试短信给紧急联系人。',
            ),
          ),
        ListTile(
          title: Text(w.pick('30-day History', '最近 30 天記錄', '最近 30 天记录')),
          trailing: TextButton(
            onPressed: history.isEmpty
                ? null
                : () => changed(store.clearHistory()),
            child: Text(w.pick('Clear', '清除', '清除')),
          ),
        ),
        if (history.isEmpty)
          ListTile(title: Text(w.pick('No entries yet', '暫無記錄', '暂无记录'))),
        for (final entry in history)
          ListTile(
            title: Text(switch (entry.event) {
              CheckInEvent.checkin => w.pick('Checked in', '平安簽到', '平安签到'),
              CheckInEvent.prompt => w.pick(
                'Inactivity prompt',
                '無活動提醒',
                '无活动提醒',
              ),
              CheckInEvent.inactivityAlert => w.pick(
                'Inactivity alert',
                '無活動通知',
                '无活动通知',
              ),
            }),
            subtitle: Text(stamp(entry.at)),
          ),
      ],
    );
  }
}
