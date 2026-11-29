import 'package:material_ui/material_ui.dart';
import 'caregiver.dart' show deviceTools;
import 'medication_alert.dart';
import 'medications.dart';
import 'words.dart';

class MedicationSettings extends StatelessWidget {
  const MedicationSettings({
    super.key,
    required this.store,
    required this.simulate,
  });
  final Medications store;
  final ValueChanged<MedicationReminder> simulate;

  @override
  Widget build(BuildContext context) {
    final w = Words(context), pick = w.pick;
    final simulateLabel = pick('Simulate Reminder Now', '立即模擬提醒', '立即模拟提醒');
    Future<void> run(Future<void> Function() action) async {
      try {
        await action();
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(w.error)));
        }
      }
    }

    Future<void> edit([MedicationReminder? r]) async {
      final value = await showDialog<MedicationReminder>(
        context: context,
        builder: (_) => _Editor(r),
      );
      if (value != null) await run(() => store.save(value));
    }

    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          FilledButton.icon(
            onPressed: () => edit(),
            icon: const Icon(Icons.add),
            label: Text(pick('Add reminder', '新增提醒', '添加提醒')),
          ),
          for (final r in store.reminders)
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    value: r.enabled,
                    onChanged: (v) => run(() => store.save(r.withEnabled(v))),
                    title: Text(r.name),
                    subtitle: Text(
                      [
                        TimeOfDay(
                          hour: r.hour,
                          minute: r.minute,
                        ).format(context),
                        if (r.dosageNote.isNotEmpty) r.dosageNote,
                      ].join(' · '),
                    ),
                  ),
                  Wrap(
                    children: [
                      TextButton(
                        onPressed: () => simulate(r),
                        child: Text(simulateLabel),
                      ),
                      IconButton(
                        tooltip: pick('Edit reminder', '編輯提醒', '编辑提醒'),
                        onPressed: () => edit(r),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                      IconButton(
                        tooltip: pick('Delete reminder', '刪除提醒', '删除提醒'),
                        onPressed: () => run(() => store.remove(r.id)),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          if (store.reminders.isEmpty)
            OutlinedButton(
              onPressed: () {
                final now = TimeOfDay.now();
                simulate(
                  MedicationReminder(
                    id: 'sample-${DateTime.now().microsecondsSinceEpoch}',
                    name: pick('Sample reminder', '示範提醒', '示范提醒'),
                    hour: now.hour,
                    minute: now.minute,
                  ),
                );
              },
              child: Text(simulateLabel),
            ),
          SwitchListTile(
            title: Text(
              pick(
                'Notify SOS contact by SMS if a dose is missed',
                '未確認服藥時傳送簡訊給緊急聯絡人',
                '未确认服药时发送短信给紧急联系人',
              ),
            ),
            value: store.notifySms,
            onChanged: (v) => run(() async {
              if (v &&
                  await deviceTools.invokeMethod<bool>('allowSms') != true) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        pick('SMS permission required.', '需要簡訊權限。', '需要短信权限。'),
                      ),
                    ),
                  );
                }
                return;
              }
              await store.setSms(v);
            }),
          ),
          const Divider(),
          ListTile(
            title: Text(pick('Check-In History', '確認紀錄', '确认记录')),
            trailing: TextButton(
              onPressed: store.history.isEmpty
                  ? null
                  : () => run(() => store.clearHistory(DateTime.now())),
              child: Text(pick('Clear', '清除', '清除')),
            ),
          ),
          for (final entry in store.history)
            ListTile(
              title: Text(entry.name),
              subtitle: Text(
                '${MaterialLocalizations.of(context).formatShortDate(entry.time)} · ${TimeOfDay.fromDateTime(entry.time).format(context)}',
              ),
              trailing: Text(checkInLabel(w, entry.status)),
            ),
        ],
      ),
    );
  }
}

class _Editor extends StatefulWidget {
  const _Editor(this.reminder);
  final MedicationReminder? reminder;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late String name = widget.reminder?.name ?? '',
      note = widget.reminder?.dosageNote ?? '';
  late int grace = widget.reminder?.missedAlertMinutes ?? 0;
  late TimeOfDay time = widget.reminder == null
      ? TimeOfDay.now()
      : TimeOfDay(hour: widget.reminder!.hour, minute: widget.reminder!.minute);
  @override
  Widget build(BuildContext context) {
    final w = Words(context), pick = w.pick;
    return AlertDialog(
      scrollable: true,
      title: Text(pick('Daily reminder', '每日提醒', '每日提醒')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            initialValue: name,
            maxLength: 80,
            decoration: InputDecoration(
              labelText: pick('Medication or routine', '藥物或日常事項', '药物或日常事项'),
            ),
            onChanged: (v) => setState(() => name = v),
          ),
          TextFormField(
            initialValue: note,
            maxLength: 120,
            decoration: InputDecoration(
              labelText: pick('Dosage note (optional)', '用量備註（選填）', '用量备注（选填）'),
            ),
            onChanged: (v) => note = v,
          ),
          ListTile(
            title: Text(time.format(context)),
            leading: const Icon(Icons.schedule),
            onTap: () async {
              final v = await showTimePicker(
                context: context,
                initialTime: time,
              );
              if (mounted && v != null) setState(() => time = v);
            },
          ),
          DropdownButtonFormField<int>(
            initialValue: grace,
            decoration: InputDecoration(
              labelText: pick('Missed after', '逾時未確認', '超时未确认'),
            ),
            items: [
              for (final n in [0, 15, 30, 60])
                DropdownMenuItem(
                  value: n,
                  child: Text(
                    n == 0
                        ? pick('Off', '關閉', '关闭')
                        : pick('$n min', '$n 分鐘', '$n 分钟'),
                  ),
                ),
            ],
            onChanged: (v) => grace = v ?? 0,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(w.cancel),
        ),
        FilledButton(
          onPressed: name.trim().isEmpty
              ? null
              : () => Navigator.pop(
                  context,
                  MedicationReminder(
                    id:
                        widget.reminder?.id ??
                        DateTime.now().microsecondsSinceEpoch.toString(),
                    name: name.trim(),
                    hour: time.hour,
                    minute: time.minute,
                    enabled: widget.reminder?.enabled ?? true,
                    dosageNote: note.trim(),
                    missedAlertMinutes: grace,
                  ),
                ),
          child: Text(w.save),
        ),
      ],
    );
  }
}
