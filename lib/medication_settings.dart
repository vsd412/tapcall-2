import 'package:material_ui/material_ui.dart';
import 'ui_sheets.dart';
import 'medication_alert.dart';
import 'medications.dart';
import 'words.dart';
import 'care_alerts.dart';

class MedicationSettings extends StatelessWidget {
  const MedicationSettings({
    super.key,
    required this.store,
    required this.simulate,
    required this.recipients,
    required this.status,
  });
  final Medications store;
  final CareRecipients recipients;
  final String? status;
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
      final value = await showTapCallDialog<MedicationReminder>(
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
          if (store.skippedInvalidData)
            Text(
              pick(
                'Some records could not be read. Check schedules and history.',
                '部分記錄無法讀取，請核對提醒及紀錄。',
                '部分记录无法读取，请核对提醒和记录。',
              ),
            ),
          FilledButton.icon(
            onPressed: () => edit(),
            icon: const Icon(Icons.add),
            label: Text(pick('Add reminder', '新增提醒', '添加提醒')),
          ),
          SwitchListTile(
            value: store.dedicated,
            onChanged: (v) => run(() => store.setDedicated(v)),
            title: Text(pick('Full medication page', '用藥專頁', '用药专页')),
            subtitle: Text(
              pick(
                'Combine all three slots into one list. Turn off for individual home cards.',
                '合併三個按鍵區顯示用藥清單，關閉後改用獨立卡片。',
                '合并三个按键区显示用药清单，关闭后改用独立卡片。',
              ),
            ),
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
                        onPressed: () => simulate(
                          MedicationReminder(
                            id: 'sample-${DateTime.now().microsecondsSinceEpoch}',
                            name: pick(
                              'Practice: ${r.name}',
                              '模擬：${r.name}',
                              '模拟：${r.name}',
                            ),
                            hour: r.hour,
                            minute: r.minute,
                          ),
                        ),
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
          ListTile(
            title: Text(pick('Skipped dose alerts', '跳過服藥通知', '跳过用药通知')),
            subtitle: Text(
              pick(
                'SMS includes the medication name and time. Practice never sends SMS.',
                '短訊包含藥名和時間。模擬時不會發送。',
                '短信包含药名和时间。模拟时不会发送。',
              ),
            ),
          ),
          recipients,
          if (status != null) Text(status!),
          SwitchListTile(
            value: store.notifySms,
            onChanged: (v) => run(() => store.setSms(v)),
            title: Text(
              pick(
                'Log missed check-ins locally',
                '逾時未確認時記錄模擬短訊',
                '超时未确认时记录模拟短信',
              ),
            ),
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
  late final nameController = TextEditingController(
    text: widget.reminder?.name,
  );
  late String note = widget.reminder?.dosageNote ?? '';
  @override
  void dispose() {
    nameController.dispose();
    super.dispose();
  }

  late bool onHome = widget.reminder?.onHome ?? true;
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
            controller: nameController,
            maxLength: 80,
            decoration: InputDecoration(
              labelText: pick('Medication or routine', '藥物或日常事項', '药物或日常事项'),
            ),
          ),
          TextFormField(
            initialValue: note,
            maxLength: 120,
            decoration: InputDecoration(
              labelText: pick('Dose per use', '每次用量／粒數', '每次用量／粒数'),
              hintText: pick('e.g. 1 tablet', '例如每次 1 粒', '例如每次 1 粒'),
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
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: onHome,
            onChanged: (v) => setState(() => onHome = v),
            title: Text(pick('Show on home screen', '在主畫面顯示', '在首页显示')),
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
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: nameController,
          builder: (context, value, _) => FilledButton(
            onPressed: value.text.trim().isEmpty
                ? null
                : () => Navigator.pop(
                    context,
                    MedicationReminder(
                      id:
                          widget.reminder?.id ??
                          DateTime.now().microsecondsSinceEpoch.toString(),
                      name: value.text.trim(),
                      hour: time.hour,
                      minute: time.minute,
                      enabled: widget.reminder?.enabled ?? true,
                      dosageNote: note.trim(),
                      onHome: onHome,
                      missedAlertMinutes: grace,
                    ),
                  ),
            child: Text(w.save),
          ),
        ),
      ],
    );
  }
}
