import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'care_alerts.dart';
import 'briefing_settings.dart';
import 'checkin.dart';
import 'words.dart';

class CheckInSettings extends StatelessWidget {
  const CheckInSettings({
    super.key,
    required this.store,
    required this.changed,
    required this.simulate,
    required this.openBriefing,
    required this.recipients,
    required this.status,
  });
  final CheckInStore store;
  final void Function(Future<void>) changed;
  final VoidCallback simulate, openBriefing;
  final CareRecipients recipients;
  final String? status;

  @override
  Widget build(BuildContext context) {
    final w = Words(context), p = w.pick;
    final l = MaterialLocalizations.of(context);
    String stamp(DateTime d) =>
        '${l.formatShortDate(d.toLocal())} · ${TimeOfDay.fromDateTime(d.toLocal()).format(context)}';
    TimeOfDay time(int n) => TimeOfDay(hour: n ~/ 60, minute: n % 60);
    Future<void> editTime([int? old]) async {
      final v = await showTimePicker(
        context: context,
        initialTime: old == null ? TimeOfDay.now() : time(old),
      );
      if (v == null || !context.mounted) return;
      final m = v.hour * 60 + v.minute;
      if (store.times.contains(m)) return;
      changed(store.setTimes([...store.times.where((t) => t != old), m]));
    }

    Future<void> editHours() async {
      final key = GlobalKey<FormState>();
      var hours = store.hours;
      final value = await showDialog<int>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: Text(p('Hours without check-in', '未簽到時數', '未签到小时数')),
          content: Form(
            key: key,
            child: TextFormField(
              initialValue: '$hours',
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(helperText: '1 – 8760'),
              validator: (v) {
                final n = int.tryParse(v ?? '') ?? 0;
                if (n < 1 || n > 8760) return '1 – 8760';
                hours = n;
                return null;
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(w.cancel),
            ),
            FilledButton(
              onPressed: () {
                if (key.currentState!.validate()) Navigator.pop(ctx, hours);
              },
              child: Text(w.save),
            ),
          ],
        ),
      );
      if (value != null && context.mounted) changed(store.setHours(value));
    }

    final history = store.history;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SwitchListTile(
          title: Text(p('Daily check-in prompts', '每日平安簽到', '每日平安签到')),
          subtitle: Text(
            p(
              '${store.times.length} per day',
              '每天 ${store.times.length} 次',
              '每天 ${store.times.length} 次',
            ),
          ),
          value: store.enabled,
          onChanged: (v) => changed(store.enable(v)),
        ),
        ListTile(
          leading: const Icon(Icons.wb_sunny_outlined),
          title: Text(briefingTitle(w)),
          subtitle: Text(
            p('Time, weather and daily tips', '時段問候、天氣與生活提示', '时段问候、天气与生活提示'),
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: openBriefing,
        ),
        Card(
          child: Column(
            children: [
              for (final m in store.times)
                ListTile(
                  leading: const Icon(Icons.schedule),
                  title: Text(time(m).format(context)),
                  onTap: () => editTime(m),
                  trailing: store.times.length == 1
                      ? const Icon(Icons.edit_outlined)
                      : IconButton(
                          tooltip: p('Remove time', '移除時間', '移除时间'),
                          icon: const Icon(Icons.remove_circle_outline),
                          onPressed: () => changed(
                            store.setTimes(store.times.where((t) => t != m)),
                          ),
                        ),
                ),
              TextButton.icon(
                onPressed: () => editTime(),
                icon: const Icon(Icons.add),
                label: Text(p('Add time', '新增時間', '添加时间')),
              ),
            ],
          ),
        ),
        ListTile(
          title: Text(p('Alert after', '未簽到告警時限', '未签到告警时限')),
          subtitle: Text(
            p(
              'Only a confirmed check-in resets the timer.',
              '只有確認平安才會重新計時。',
              '只有确认平安才会重新计时。',
            ),
          ),
          trailing: Text(
            p('${store.hours} h', '${store.hours} 小時', '${store.hours} 小时'),
          ),
          onTap: editHours,
        ),
        if (store.lastCheckIn case final d?)
          ListTile(
            title: Text(p('Last check-in', '上次簽到', '上次签到')),
            subtitle: Text(stamp(d)),
          ),
        if (store.timeoutAt case final due?)
          ListTile(
            title: Text(p('SMS deadline', '短訊告警時間', '短信告警时间')),
            subtitle: Text(stamp(due)),
          ),
        recipients,
        if (status != null) Text(status!),
        OutlinedButton(
          onPressed: simulate,
          child: Text(p('Preview prompt', '預覽簽到提醒', '预览签到提醒')),
        ),
        ListTile(
          title: Text(p('30-day History', '最近 30 天記錄', '最近 30 天记录')),
          trailing: TextButton(
            onPressed: history.isEmpty
                ? null
                : () => changed(store.clearHistory()),
            child: Text(p('Clear', '清除', '清除')),
          ),
        ),
        for (final e in history)
          ListTile(
            title: Text(switch (e.event) {
              CheckInEvent.checkin => p('Checked in', '平安簽到', '平安签到'),
              CheckInEvent.prompt => p('Scheduled prompt', '定時提醒', '定时提醒'),
              CheckInEvent.timeout => p('Check-in overdue', '簽到逾時', '签到超时'),
            }),
            subtitle: Text(stamp(e.at)),
          ),
      ],
    );
  }
}
